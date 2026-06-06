#!/usr/bin/env python3
"""App Store Connect setup helper for Tri-Add (app id 860253889).

Reads ASC creds from the environment (ASC_API_KEY_ID, ASC_API_ISSUER_ID and the
matching ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8) and:

  status          (default) read-only: print the app, its bundle ids, existing
                  Game Center achievements + leaderboards, and current price.

  --apply         perform the additive setup against the LIVE app:
                    * ensure new leaderboards (triadd.max.difficulty,
                      triadd.coop.streak, triadd.global.wins)
                    * ensure new achievements (triadd.*)
                  (Legacy grp.* ids already exist and are left untouched.)

Pricing ($4.99 / Tier 5) and App Group + bundle-id registration are intentionally
NOT automated here — they're consequential and easiest/safest to confirm in the
ASC and Developer portal UIs (see AppStore/release-checklist.md). The create
helpers below are scaffolded with the exact endpoints and gated behind --apply.

This file deliberately ships the READ-ONLY path working end-to-end so you can
verify the live state before any mutation.
"""
import base64, json, os, sys, time, urllib.request, urllib.error

APP_ID = "860253889"
NEW_LEADERBOARDS = [
    ("triadd.max.difficulty", "Max Difficulty"),
    ("triadd.coop.streak", "Best Co-op Streak"),
    ("triadd.global.wins", "Competitive Wins"),
    ("triadd.paint.score", "Paint Mode"),
]
NEW_ACHIEVEMENTS = [
    ("triadd.subtractive.first", "Mixing Paint"),
    ("triadd.subtractive.master", "Pigment Master"),
    ("triadd.inversion.first", "Flipped"),
    ("triadd.inversion.survivor", "Inversion Survivor"),
    ("triadd.difficulty.high", "Into the Deep"),
    ("triadd.difficulty.max", "Maxed Out"),
    ("triadd.coop.complete", "Better Together"),
    ("triadd.multiplayer.win", "Victory"),
    ("triadd.multiplayer.tenwins", "Champion"),
    ("triadd.streak.perfect10", "Flawless"),
]
BASE = "https://api.appstoreconnect.apple.com"


def make_jwt():
    iss = os.environ.get("ASC_API_ISSUER_ID")
    kid = os.environ.get("ASC_API_KEY_ID")
    if not iss or not kid:
        sys.exit("Set ASC_API_ISSUER_ID and ASC_API_KEY_ID in the environment.")
    keypath = os.path.expanduser(f"~/.appstoreconnect/private_keys/AuthKey_{kid}.p8")
    if not os.path.exists(keypath):
        sys.exit(f"Missing key: {keypath}")
    from cryptography.hazmat.primitives.serialization import load_pem_private_key
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives import hashes
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

    def b64(b): return base64.urlsafe_b64encode(b).rstrip(b"=")
    key = load_pem_private_key(open(keypath, "rb").read(), password=None)
    now = int(time.time())
    header = {"alg": "ES256", "kid": kid, "typ": "JWT"}
    payload = {"iss": iss, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}
    seg = b64(json.dumps(header).encode()) + b"." + b64(json.dumps(payload).encode())
    der = key.sign(seg, ec.ECDSA(hashes.SHA256()))
    r, s = decode_dss_signature(der)
    sig = b64(r.to_bytes(32, "big") + s.to_bytes(32, "big"))
    return (seg + b"." + sig).decode()


def api(token, path, method="GET", body=None):
    url = path if path.startswith("http") else BASE + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Authorization": "Bearer " + token,
                                          "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            return json.load(r) if r.read else {}
    except urllib.error.HTTPError as e:
        print(f"  ! {method} {path} -> {e.code}: {e.read().decode()[:300]}")
        return None


def status(token):
    print(f"== App {APP_ID} ==")
    app = api(token, f"/v1/apps/{APP_ID}?fields[apps]=name,bundleId,sku")
    if app:
        a = app["data"]["attributes"]
        print(f"  name={a.get('name')} bundleId={a.get('bundleId')} sku={a.get('sku')}")
    print("== Game Center detail / achievements / leaderboards ==")
    gc = api(token, f"/v1/apps/{APP_ID}/gameCenterDetail")
    if gc and gc.get("data"):
        gcid = gc["data"]["id"]
        ach = api(token, f"/v1/gameCenterDetails/{gcid}/gameCenterAchievements?limit=200&fields[gameCenterAchievements]=referenceName,vendorIdentifier")
        for x in (ach or {}).get("data", []):
            print("  achievement:", x["attributes"].get("vendorIdentifier"), "—", x["attributes"].get("referenceName"))
        lb = api(token, f"/v1/gameCenterDetails/{gcid}/gameCenterLeaderboards?limit=200&fields[gameCenterLeaderboards]=referenceName,vendorIdentifier")
        for x in (lb or {}).get("data", []):
            print("  leaderboard:", x["attributes"].get("vendorIdentifier"), "—", x["attributes"].get("referenceName"))
    else:
        print("  (no Game Center detail — enable Game Center on the app first)")
    print("\nDry run. Re-run with --apply to create the new triadd.* ids.")
    print("Pricing ($4.99) + App Group + bundle ids: do in the portal (see release-checklist.md).")


def apply(token):
    gc = api(token, f"/v1/apps/{APP_ID}/gameCenterDetail")
    if not gc or not gc.get("data"):
        sys.exit("No Game Center detail; enable Game Center on the app in ASC first.")
    gcid = gc["data"]["id"]
    existing_ach = {x["attributes"]["vendorIdentifier"]
                    for x in (api(token, f"/v1/gameCenterDetails/{gcid}/gameCenterAchievements?limit=200&fields[gameCenterAchievements]=vendorIdentifier") or {}).get("data", [])}
    for vid, name in NEW_ACHIEVEMENTS:
        if vid in existing_ach:
            print("  ok (exists):", vid); continue
        body = {"data": {"type": "gameCenterAchievements", "attributes": {
            "referenceName": name, "vendorIdentifier": vid, "points": 10,
            "showBeforeEarned": True, "repeatable": False},
            "relationships": {"gameCenterDetail": {"data": {"type": "gameCenterDetails", "id": gcid}}}}}
        r = api(token, "/v1/gameCenterAchievements", "POST", body)
        print(("  created:" if r else "  FAILED:"), vid,
              "(add a localization + image in ASC to make it live)")
    # Leaderboards: create as needed (single-recurring, high-to-low).
    existing_lb = {x["attributes"]["vendorIdentifier"]
                   for x in (api(token, f"/v1/gameCenterDetails/{gcid}/gameCenterLeaderboards?limit=200&fields[gameCenterLeaderboards]=vendorIdentifier") or {}).get("data", [])}
    for vid, name in NEW_LEADERBOARDS:
        if vid in existing_lb:
            print("  ok (exists):", vid); continue
        body = {"data": {"type": "gameCenterLeaderboards", "attributes": {
            "referenceName": name, "vendorIdentifier": vid,
            "defaultFormatter": "INTEGER", "submissionType": "BEST_SCORE",
            "scoreSortType": "DESC", "recurrenceDuration": None},
            "relationships": {"gameCenterDetail": {"data": {"type": "gameCenterDetails", "id": gcid}}}}}
        r = api(token, "/v1/gameCenterLeaderboards", "POST", body)
        print(("  created:" if r else "  FAILED:"), vid,
              "(add a localization in ASC to make it live)")


def main():
    token = make_jwt()
    if "--apply" in sys.argv:
        print("APPLYING additive Game Center setup to LIVE app", APP_ID)
        apply(token)
    else:
        status(token)


if __name__ == "__main__":
    main()
