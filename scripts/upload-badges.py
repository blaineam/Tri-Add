#!/usr/bin/env python3
"""Generate on-brand Game Center achievement badge images (the Tri-Add mark on a
per-achievement colored glow) and upload them to the live app's new triadd.*
achievements via the ASC API's 3-step image upload (reserve → PUT → commit).

Run after asc-setup.py --apply has created the achievements + localizations.
Env: ASC_API_KEY_ID, ASC_API_ISSUER_ID (+ the .p8 key). Idempotent-ish: skips
achievements that already have an image."""
import hashlib, importlib.util, io, os, sys, urllib.request, urllib.error
from PIL import Image, ImageDraw, ImageChops

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("asc", os.path.join(ROOT, "scripts/asc-setup.py"))
asc = importlib.util.module_from_spec(spec); spec.loader.exec_module(asc)
spec2 = importlib.util.spec_from_file_location("icon", os.path.join(ROOT, "scripts/generate-icon.py"))
icon = importlib.util.module_from_spec(spec2); spec2.loader.exec_module(icon)

# Per-achievement glow hue (RGB).
HUES = {
    "triadd.subtractive.first": (150, 80, 220),
    "triadd.subtractive.master": (110, 40, 200),
    "triadd.inversion.first": (180, 60, 230),
    "triadd.inversion.survivor": (90, 70, 240),
    "triadd.difficulty.high": (240, 120, 40),
    "triadd.difficulty.max": (240, 60, 60),
    "triadd.coop.complete": (40, 200, 160),
    "triadd.multiplayer.win": (240, 200, 40),
    "triadd.multiplayer.tenwins": (240, 170, 30),
    "triadd.streak.perfect10": (60, 200, 240),
}


def badge(hue, px=1024):
    """Opaque badge: radial colored glow + the Tri-Add petals."""
    SS = 2
    S = px * SS
    img = Image.new("RGB", (S, S), (16, 16, 22))
    # radial glow
    cx = cy = S / 2
    glow = Image.new("RGB", (S, S), (0, 0, 0))
    dg = ImageDraw.Draw(glow)
    steps = 60
    for i in range(steps, 0, -1):
        t = i / steps
        rad = (S * 0.62) * t
        col = tuple(int(c * (1 - t) * 0.5) for c in hue)
        dg.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=col)
    img = ImageChops.add(img, glow)
    img = ImageChops.add(img, icon.mixed_layer(S, S))
    return img.resize((px, px), Image.LANCZOS)


def api_raw(token, method, url, data=None, headers=None, auth=True):
    h = {}
    if auth:
        h["Authorization"] = "Bearer " + token
    if headers:
        for k, v in headers.items():
            h[k] = v
    req = urllib.request.Request(url, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            body = r.read()
            return body
    except urllib.error.HTTPError as e:
        print("  ! upload", method, "->", e.code, e.read().decode()[:200])
        return None


def main():
    token = asc.make_jwt()
    gcid = asc.api(token, "/v1/apps/860253889/gameCenterDetail")["data"]["id"]
    ach = asc.api(token, f"/v1/gameCenterDetails/{gcid}/gameCenterAchievements?limit=200&fields[gameCenterAchievements]=vendorIdentifier")
    for a in ach.get("data", []):
        vid = a["attributes"]["vendorIdentifier"]
        if vid not in HUES:
            continue
        # localization id (en-US) — fetched directly per achievement.
        locs = asc.api(token, f"/v1/gameCenterAchievements/{a['id']}/localizations?limit=20&fields[gameCenterAchievementLocalizations]=locale")
        loc_id = None
        for li in (locs or {}).get("data", []):
            if li["attributes"].get("locale") == "en-US":
                loc_id = li["id"]; break
        if not loc_id and (locs or {}).get("data"):
            loc_id = locs["data"][0]["id"]
        if not loc_id:
            print("  no localization for", vid); continue
        # already has image? complete → skip; incomplete (reserved) → delete + redo.
        existing = asc.api(token, f"/v1/gameCenterAchievementLocalizations/{loc_id}/gameCenterAchievementImage")
        if existing and existing.get("data"):
            state = existing["data"]["attributes"].get("assetDeliveryState", {}).get("state")
            if state == "COMPLETE":
                print("  image exists:", vid); continue
            api_raw(token, "DELETE", asc.BASE + f"/v1/gameCenterAchievementImages/{existing['data']['id']}")

        buf = io.BytesIO(); badge(HUES[vid]).save(buf, format="PNG"); data = buf.getvalue()
        md5 = hashlib.md5(data).hexdigest()
        # 1) reserve
        body = {"data": {"type": "gameCenterAchievementImages",
                         "attributes": {"fileName": f"{vid}.png", "fileSize": len(data)},
                         "relationships": {"gameCenterAchievementLocalization": {
                             "data": {"type": "gameCenterAchievementLocalizations", "id": loc_id}}}}}
        rec = asc.api(token, "/v1/gameCenterAchievementImages", "POST", body)
        if not rec:
            print("  reserve FAIL:", vid); continue
        img_id = rec["data"]["id"]
        ops = rec["data"]["attributes"].get("uploadOperations") or []
        ok = True
        for op in ops:
            hdrs = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
            seg = data[op.get("offset", 0): op.get("offset", 0) + op.get("length", len(data))]
            if api_raw(token, op["method"], op["url"], data=seg, headers=hdrs, auth=False) is None:
                ok = False; break
        if not ok:
            print("  PUT FAIL:", vid); continue
        # 3) commit
        patch = {"data": {"type": "gameCenterAchievementImages", "id": img_id,
                          "attributes": {"uploaded": True}}}
        done = asc.api(token, f"/v1/gameCenterAchievementImages/{img_id}", "PATCH", patch)
        print(("  uploaded:" if done else "  commit FAIL:"), vid)


if __name__ == "__main__":
    main()
