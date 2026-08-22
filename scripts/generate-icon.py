#!/usr/bin/env python3
"""Generate Tri-Add icons: three circles arranged symmetrically at 120°, but
only the MIXED (overlapping) regions are drawn — the pairwise lenses (yellow,
cyan, magenta) plus the triple-overlap center, which additively becomes white.
The single-circle-only areas stay as the dark background, matching the original
icon's "inner mixed colors only" look. Symmetric for all three points.

The watchOS icon is the same mark on a lighter neutral field (WATCH_BG). The
Watch Home Screen is pure black and the HIG says "Avoid using black for your
icon's background. Lighten a black background so the icon doesn't blend into
the display background" — App Review rejected 2.4.0 (build 8) over it. iOS and
the iMessage extension keep BG."""
import math
import os
from PIL import Image, ImageDraw, ImageChops, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BG = (18, 18, 24)
WATCH_BG = (58, 58, 66)  # #3A3A42 — watch only; reads as a disc on the black Home Screen
SS = 4  # supersample factor for anti-aliasing


def mixed_layer(W, H):
    """An RGB image (black where nothing) with only the additive intersection
    regions painted. Sized W×H at supersample; circles centered on min dim."""
    cx, cy = W / 2, H / 2
    base = min(W, H)
    ring = base * 0.205
    r = base * 0.305
    centers = []
    for deg in (-90.0, 30.0, 150.0):
        a = math.radians(deg)
        centers.append((cx + ring * math.cos(a), cy + ring * math.sin(a)))

    masks = []
    for (x, y) in centers:
        m = Image.new("L", (W, H), 0)
        ImageDraw.Draw(m).ellipse([x - r, y - r, x + r, y + r], fill=255)
        masks.append(m)

    colors = [(255, 0, 0), (0, 255, 0), (0, 0, 255)]
    mixed = Image.new("RGB", (W, H), (0, 0, 0))
    for i, j in ((0, 1), (1, 2), (0, 2)):
        inter = ImageChops.multiply(masks[i], masks[j])
        mc = tuple(min(255, colors[i][k] + colors[j][k]) for k in range(3))
        contrib = Image.composite(Image.new("RGB", (W, H), mc),
                                  Image.new("RGB", (W, H), (0, 0, 0)), inter)
        mixed = ImageChops.add(mixed, contrib)  # additive → triple overlap = white
    return mixed


def render(w, h, bg=BG):
    W, H = w * SS, h * SS
    petals = mixed_layer(W, H)
    # Premium glow: a wide soft bloom + a tighter bloom behind the crisp petals,
    # plus a faint central white core, over a subtly vignetted dark field.
    base = Image.new("RGB", (W, H), bg)
    # vignette: brighten center a touch so the mark sits in a soft pool of light.
    vig = Image.new("L", (W, H), 0)
    dv = ImageDraw.Draw(vig)
    cx, cy = W / 2, H / 2
    rad = min(W, H) * 0.42
    dv.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=40)
    vig = vig.filter(ImageFilter.GaussianBlur(W * 0.10))
    base = ImageChops.add(base, Image.merge("RGB", (vig, vig, vig)))

    wide = petals.filter(ImageFilter.GaussianBlur(W * 0.045))
    tight = petals.filter(ImageFilter.GaussianBlur(W * 0.012))
    icon = base
    icon = ImageChops.add(icon, _scale_rgb(wide, 0.55))
    icon = ImageChops.add(icon, _scale_rgb(tight, 0.8))
    icon = ImageChops.add(icon, petals)
    return icon.resize((w, h), Image.LANCZOS)


def _scale_rgb(img, factor):
    return img.point(lambda v: int(v * factor))


def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path)
    print("wrote", os.path.relpath(path, ROOT))


def main():
    save(render(1024, 1024),
         os.path.join(ROOT, "TriAdd/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"))
    save(render(1024, 1024, bg=WATCH_BG),
         os.path.join(ROOT, "TriAddWatch/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"))

    # iMessage extension icon — a .stickersiconset (NOT .appiconset; that's what
    # the App Store validator requires for a Messages extension).
    mdir = os.path.join(ROOT, "TriAddMessages/Assets.xcassets/iMessage App Icon.stickersiconset")
    sizes = {
        "icon-60x45@2x.png": (120, 90),
        "icon-60x45@3x.png": (180, 135),
        "icon-67x50@2x.png": (134, 100),
        "icon-74x55@2x.png": (148, 110),
        "icon-27x20@2x.png": (54, 40),
        "icon-27x20@3x.png": (81, 60),
        "icon-32x24@2x.png": (64, 48),
        "icon-32x24@3x.png": (96, 72),
        "icon-1024x768.png": (1024, 768),
    }
    for name, (w, h) in sizes.items():
        save(render(w, h), os.path.join(mdir, name))
    contents = {
        "images": [
            {"filename": "icon-60x45@2x.png", "idiom": "iphone", "scale": "2x", "size": "60x45"},
            {"filename": "icon-60x45@3x.png", "idiom": "iphone", "scale": "3x", "size": "60x45"},
            {"filename": "icon-67x50@2x.png", "idiom": "ipad", "scale": "2x", "size": "67x50"},
            {"filename": "icon-74x55@2x.png", "idiom": "ipad", "scale": "2x", "size": "74x55"},
            {"filename": "icon-27x20@2x.png", "idiom": "universal", "platform": "ios", "scale": "2x", "size": "27x20"},
            {"filename": "icon-27x20@3x.png", "idiom": "universal", "platform": "ios", "scale": "3x", "size": "27x20"},
            {"filename": "icon-32x24@2x.png", "idiom": "universal", "platform": "ios", "scale": "2x", "size": "32x24"},
            {"filename": "icon-32x24@3x.png", "idiom": "universal", "platform": "ios", "scale": "3x", "size": "32x24"},
            {"filename": "icon-1024x768.png", "idiom": "ios-marketing", "platform": "ios", "scale": "1x", "size": "1024x768"},
        ],
        "info": {"author": "xcode", "version": 1},
    }
    import json
    with open(os.path.join(mdir, "Contents.json"), "w") as f:
        json.dump(contents, f, indent=2)
    print("wrote", os.path.relpath(os.path.join(mdir, "Contents.json"), ROOT))


if __name__ == "__main__":
    main()
