#!/usr/bin/env python3
"""Generate Tri-Add app icons: a dark rounded field with three overlapping
additive RGB circles (the 'tri-add' mark). Produces the iOS app icon, the
watchOS icon, and the full iMessage App Icon set."""
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def draw_square(px):
    """Square icon: dark field + three additive circles."""
    scale = 4
    s = px * scale
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # Background (rounded handled by the system mask; fill full square).
    d.rounded_rectangle([0, 0, s, s], radius=int(s * 0.22), fill=(18, 18, 24, 255))
    _circles(img, s, s)
    return img.resize((px, px), Image.LANCZOS)


def draw_wide(w, h):
    """Wide messages icon (3:2-ish): dark field + circles centered."""
    scale = 4
    W, H = w * scale, h * scale
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W, H], fill=(18, 18, 24, 255))
    _circles(img, W, H)
    return img.resize((w, h), Image.LANCZOS)


def _circles(img, W, H):
    """Three translucent RGB circles blended additively (screen)."""
    cx, cy = W / 2, H / 2
    r = min(W, H) * 0.30
    off = r * 0.62
    placements = [
        ((255, 40, 40), (cx - off, cy - off * 0.55)),
        ((40, 255, 60), (cx + off, cy - off * 0.55)),
        ((50, 90, 255), (cx, cy + off * 0.75)),
    ]
    for color, (x, y) in placements:
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        dl = ImageDraw.Draw(layer)
        dl.ellipse([x - r, y - r, x + r, y + r], fill=color + (255,))
        # Additive blend onto base.
        base = img.convert("RGB")
        add = Image.blend(base, _screen(base, layer.convert("RGB")), 1.0)
        img.paste(add, (0, 0))


def _screen(a, b):
    from PIL import ImageChops
    return ImageChops.screen(a, b)


def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path)
    print("wrote", os.path.relpath(path, ROOT))


def main():
    # iOS app icon — single 1024 universal.
    save(draw_square(1024),
         os.path.join(ROOT, "TriAdd/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"))
    # watchOS icon — single 1024.
    save(draw_square(1024),
         os.path.join(ROOT, "TriAddWatch/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"))

    # iMessage App Icon set — full required sizes.
    mdir = os.path.join(ROOT, "TriAddMessages/Assets.xcassets/iMessage App Icon.appiconset")
    wide = {
        "icon-iphone-60-45@2x.png": (120, 90),
        "icon-iphone-60-45@3x.png": (180, 135),
        "icon-ipad-67-50@2x.png": (134, 100),
        "icon-ipad-74-55@2x.png": (148, 110),
        "icon-messages-27-20@2x.png": (54, 40),
        "icon-messages-27-20@3x.png": (81, 60),
        "icon-messages-32-24@2x.png": (64, 48),
        "icon-messages-32-24@3x.png": (96, 72),
        "icon-appstore-1024-768.png": (1024, 768),
        "icon-messages-1024-1024.png": (1024, 1024),
    }
    for name, (w, h) in wide.items():
        if w == h:
            save(draw_square(w), os.path.join(mdir, name))
        else:
            save(draw_wide(w, h), os.path.join(mdir, name))


if __name__ == "__main__":
    main()
