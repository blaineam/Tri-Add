#!/usr/bin/env python3
"""Replace every Game Center achievement image on the live app with the cohesive
art rendered by achievement-art.swift (/tmp/triadd-ach/<vendorId>.png).

For each achievement: find its en-US localization, DELETE any existing image,
then reserve → PUT → commit the new one. Env: ASC_API_KEY_ID/ISSUER_ID + .p8."""
import hashlib, importlib.util, os, sys, urllib.request, urllib.error

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("asc", os.path.join(ROOT, "scripts/asc-setup.py"))
asc = importlib.util.module_from_spec(spec); spec.loader.exec_module(asc)
ART = "/tmp/triadd-ach"


def raw(token, method, url, data=None, headers=None, auth=True):
    h = {"Authorization": "Bearer " + token} if auth else {}
    for k, v in (headers or {}).items():
        h[k] = v
    req = urllib.request.Request(url, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.read()
    except urllib.error.HTTPError as e:
        if e.code in (200, 201, 204):
            return b""
        print("  ! ", method, "->", e.code, e.read().decode()[:160])
        return None


def main():
    token = asc.make_jwt()
    gcid = asc.api(token, "/v1/apps/860253889/gameCenterDetail")["data"]["id"]
    ach = asc.api(token, f"/v1/gameCenterDetails/{gcid}/gameCenterAchievements?limit=200&fields[gameCenterAchievements]=vendorIdentifier")
    for a in ach.get("data", []):
        vid = a["attributes"]["vendorIdentifier"]
        png = os.path.join(ART, f"{vid}.png")
        if not os.path.exists(png):
            print("  skip (no art):", vid); continue
        # en-US localization
        locs = asc.api(token, f"/v1/gameCenterAchievements/{a['id']}/localizations?limit=20&fields[gameCenterAchievementLocalizations]=locale")
        loc_id = None
        for li in (locs or {}).get("data", []):
            if li["attributes"].get("locale") == "en-US": loc_id = li["id"]; break
        if not loc_id and (locs or {}).get("data"): loc_id = locs["data"][0]["id"]
        if not loc_id:
            print("  no localization:", vid); continue
        # delete existing image
        ex = asc.api(token, f"/v1/gameCenterAchievementLocalizations/{loc_id}/gameCenterAchievementImage")
        if ex and ex.get("data"):
            raw(token, "DELETE", asc.BASE + f"/v1/gameCenterAchievementImages/{ex['data']['id']}")
        # reserve
        data = open(png, "rb").read()
        body = {"data": {"type": "gameCenterAchievementImages",
                         "attributes": {"fileName": f"{vid}.png", "fileSize": len(data)},
                         "relationships": {"gameCenterAchievementLocalization": {
                             "data": {"type": "gameCenterAchievementLocalizations", "id": loc_id}}}}}
        rec = asc.api(token, "/v1/gameCenterAchievementImages", "POST", body)
        if not rec:
            print("  reserve FAIL:", vid); continue
        img_id = rec["data"]["id"]
        ok = True
        for op in rec["data"]["attributes"].get("uploadOperations", []):
            hdrs = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
            seg = data[op.get("offset", 0): op.get("offset", 0) + op.get("length", len(data))]
            if raw(token, op["method"], op["url"], data=seg, headers=hdrs, auth=False) is None:
                ok = False; break
        if not ok:
            print("  PUT FAIL:", vid); continue
        done = asc.api(token, f"/v1/gameCenterAchievementImages/{img_id}", "PATCH",
                       {"data": {"type": "gameCenterAchievementImages", "id": img_id,
                                 "attributes": {"uploaded": True}}})
        print(("  replaced:" if done else "  commit FAIL:"), vid)


if __name__ == "__main__":
    main()
