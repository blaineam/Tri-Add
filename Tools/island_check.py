#!/usr/bin/env python3
"""Exit 1 when a portrait 6.9" iPhone capture shows the Dynamic Island EXPANDED
(a Live Activity / system animation mid-flight). A resting island (~283x109 px
on the iPhone 18 Pro Max sim) is fine: the Monkr bezel draws the same island
over it, so it vanishes in the framed image. Only an island wider or taller
than the resting pill would show past the bezel's. Non-1320-wide frames pass.

Adapted from Ridgeshot's check, which rejected ANY black pill — under load the
iOS 27 sim often keeps the resting island painted for a whole locale, and that
rejected clean frames indefinitely."""
import sys
from PIL import Image

REST_W, REST_H = 300, 125      # resting island + margin, in pixels

im = Image.open(sys.argv[1]).convert("RGB")
w, h = im.size
if w != 1320:
    sys.exit(0)
px = im.load()
dark = lambda x, y: sum(px[x, y]) < 30
cx, cy = w // 2, 95                # island centre on the 18 Pro Max
if not dark(cx, cy):
    sys.exit(0)                    # no island painted at all — clean
left = right = cx
while left > 0 and dark(left - 1, cy):
    left -= 1
while right < w - 1 and dark(right + 1, cy):
    right += 1
top = bottom = cy
while top > 0 and dark(cx, top - 1):
    top -= 1
while bottom < h - 1 and dark(cx, bottom + 1):
    bottom += 1
width, height = right - left, bottom - top
if width > 1100:
    sys.exit(0)                    # dark app content behind the bar, not an island
if width > REST_W or height > REST_H:
    print(f"island {width}x{height}px — expanded (resting is ~283x109)", file=sys.stderr)
    sys.exit(1)
sys.exit(0)
