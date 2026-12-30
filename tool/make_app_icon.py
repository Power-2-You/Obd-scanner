#!/usr/bin/env python3
"""Draws the app icon and launch image: the car's OBD2 socket, pins lit gold.

    python3 tool/make_app_icon.py      # needs Pillow

Same geometry as lib/presentation/widgets/obd_port.dart (SAE J1962: a
wide-topped shell, two rows of eight pins). Icons at 60 px and under drop to
four thicker pins a row, so they still read as pins.
Icons are opaque with square corners: iOS and Android round them themselves.
"""

import json
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
INK, GOLD = (0x14, 0x17, 0x1A), (0xEB, 0xC5, 0x65)
SHELL, RIM = (0x2B, 0x30, 0x36), (0x8A, 0x93, 0x9D)
RECESS, KEY = (0x08, 0x09, 0x0A), (0x3A, 0x41, 0x49)


def shell(box, slant, radius, steps=24):
    """Rounded trapezium as points: wider at the top, as the socket is."""
    left, top, right, bottom = box
    pts = [(left, top), (right, top), (right - slant, bottom), (left + slant, bottom)]
    out = []
    for i, p in enumerate(pts):
        ends = []
        for q in (pts[i - 1], pts[(i + 1) % 4]):
            d = ((q[0] - p[0]) ** 2 + (q[1] - p[1]) ** 2) ** 0.5
            ends.append(tuple(p[k] + (q[k] - p[k]) / d * radius for k in (0, 1)))
        a, b = ends
        for s in range(steps + 1):
            t = s / steps
            out.append(tuple((1 - t) ** 2 * a[k] + 2 * t * (1 - t) * p[k] + t * t * b[k] for k in (0, 1)))
    return out


def port(draw, cx, cy, w, small=False):
    # A little taller than the in-app drawing so it fills a square better.
    h = w * 0.52
    x, y = cx - w / 2, cy - h / 2
    rim = w * (0.034 if small else 0.022)

    def trap(inset, slant, radius, fill):
        draw.polygon(shell((x + inset, y + inset, x + w - inset, y + h - inset), slant, radius), fill=fill)

    trap(0, w * 0.085, w * 0.07, RIM)
    trap(rim, w * 0.08, w * 0.055, SHELL)
    trap(w * (0.06 if small else 0.065), w * 0.066, w * 0.035, RECESS)

    def bar(px, py, bw, bh, r, fill):
        draw.rounded_rectangle((px - bw / 2, py - bh / 2, px + bw / 2, py + bh / 2), r, fill=fill)

    if not small:
        bar(cx, cy, w * 0.56, h * 0.045, h * 0.022, KEY)
    n = 4 if small else 8
    pw, ph = (w * 0.088, h * 0.235) if small else (w * 0.048, h * 0.205)
    for row, (span, oy) in enumerate(((0.55, 0.325), (0.47, 0.675)) if small else ((0.71, 0.315), (0.62, 0.685))):
        for i in range(n):
            bar(cx - w * span / 2 + w * span * i / (n - 1), y + h * oy, pw, ph, pw * 0.28, GOLD)


def icon(size, width=0.8):
    big = max(size * 8, 1024) if size < 1024 else size * 4
    im = Image.new("RGB", (big, big), INK)
    port(ImageDraw.Draw(im), big / 2, big / 2, big * width, small=size <= 60)
    return im.resize((size, size), Image.LANCZOS)


def launch(size):
    big = size * 8
    im = Image.new("RGBA", (big, big), (0x14, 0x17, 0x1A, 0))
    port(ImageDraw.Draw(im), big / 2, big / 2, big * 0.96)
    return im.resize((size, size), Image.LANCZOS)


def save(im, path):
    im.save(ROOT / path, optimize=True)


def main():
    ios = Path("ios/Runner/Assets.xcassets")
    entries = json.loads((ROOT / ios / "AppIcon.appiconset/Contents.json").read_text())["images"]
    for e in entries:
        px = round(float(e["size"].split("x")[0]) * int(e["scale"][0]))
        save(icon(px), ios / "AppIcon.appiconset" / e["filename"])
    for i, suffix in enumerate(("", "@2x", "@3x"), 1):
        save(launch(96 * i), ios / f"LaunchImage.imageset/LaunchImage{suffix}.png")
    for path in sorted((ROOT / "android/app/src/main/res").glob("mipmap-*/*.png")):
        save(icon(Image.open(path).width), path.relative_to(ROOT))
    save(icon(32), "web/favicon.png")
    for px in (192, 512):
        save(icon(px), f"web/icons/Icon-{px}.png")
        # Maskable icons may be cropped to a circle: keep clear of the edge.
        save(icon(px, 0.68), f"web/icons/Icon-maskable-{px}.png")
    save(icon(1024), "assets/brand/app_icon_1024.png")
    save(icon(1024), "docs/app_icon_placeholder_1024.png")


if __name__ == "__main__":
    main()
