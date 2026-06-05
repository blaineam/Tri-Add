#!/usr/bin/env python3
"""Generate Tri-Add's .monkr App Store frame templates from Pinline's (closest
sibling — it already has iphone / ipad / imessage device frames at the right
canvas sizes). We keep the device frames, canvas, padding, export config, and
scene layout, and re-theme the background to the Tri-Add spectrum gradient. The
placeholder screenshots are blanked — the Monkr CLI injects the real captures at
render time (`monkr render <design> --screenshots <rawDir>`)."""
import json, os

APPS = os.path.expanduser("~/Documents/mine/Personal/Apps")
OUT = os.path.join(APPS, "Tri-Add/docs/appstore-screenshots")

# (source .monkr, output name)
MAP = [
    ("Pinline/docs/appstore-screenshots/Pinline-iphone.monkr", "TriAdd-iphone.monkr"),
    ("Pinline/docs/appstore-screenshots/Pineline-ipad.monkr", "TriAdd-ipad.monkr"),
    ("Pinline/docs/appstore-screenshots/Pinline-imessage-iphone.monkr", "TriAdd-imessage-iphone.monkr"),
]

# Tri-Add spectrum: near-black field with faint additive RGB pools.
GRADIENT = ("radial-gradient(circle at 28% 22%, rgba(255,60,60,0.20) 0%, transparent 46%), "
            "radial-gradient(circle at 72% 22%, rgba(60,255,90,0.18) 0%, transparent 46%), "
            "radial-gradient(circle at 50% 72%, rgba(70,110,255,0.20) 0%, transparent 52%), "
            "linear-gradient(160deg, #121218 0%, #1a1a2a 58%, #241a33 100%)")


def retheme(d):
    d.setdefault("background", {})
    d["background"]["type"] = "gradient"
    d["background"]["gradientName"] = "Tri-Add Spectrum"
    d["background"]["gradientCss"] = GRADIENT
    d["background"]["solidColor"] = "#121218"
    d["background"]["imageUrl"] = ""   # drop Pinline's embedded hero jpg
    # Blank placeholder screenshots — the CLI injects real captures per render.
    for so in d.get("sceneObjects", []):
        if "screenshotUrl" in so: so["screenshotUrl"] = ""
        if "screenshotFile" in so: so["screenshotFile"] = ""
        if "extraScreenshots" in so: so["extraScreenshots"] = []
    return d


def main():
    os.makedirs(OUT, exist_ok=True)
    for src, name in MAP:
        sp = os.path.join(APPS, src)
        if not os.path.exists(sp):
            print("  ! missing source:", src); continue
        d = retheme(json.load(open(sp)))
        outp = os.path.join(OUT, name)
        json.dump(d, open(outp, "w"), indent=2)
        print(f"wrote {name}  ({os.path.getsize(sp)//1024}KB → {os.path.getsize(outp)//1024}KB)")


if __name__ == "__main__":
    main()
