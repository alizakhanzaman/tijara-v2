"""Generate Tijara launcher icons + native splash images from the Tarazu-T mark.

Dev-only tool (Pillow), not shipped in the app. Re-run after changing the mark:
    python tool/brand/generate_icons.py          (from mobile/)

The geometry mirrors assets/brand/logo_mark.svg and lib/widgets/brand/tijara_mark.dart
(64x64 design grid). Everything is drawn 4x supersampled then downscaled, so edges
are smooth at every density.
"""
from __future__ import annotations

import json
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GREEN = (0, 106, 78, 255)        # #006A4E bottle green
GREEN_DEEP = (0, 69, 47, 255)    # #00452F hero / splash shade
BONE = (245, 240, 230, 255)      # #F5F0E6
ACCENT_ON_GREEN = (240, 138, 114, 255)  # #F08A72 vermillion-300 (reads on green)
SS = 4  # supersample factor


def _mark(d: ImageDraw.ImageDraw, ox: float, oy: float, s: float, ink, accent) -> None:
    """Draw the Tarazu-T mark: 64-unit grid at origin (ox, oy), scale s px/unit."""
    def P(x, y):
        return (ox + x * s, oy + y * s)

    def rrect(x, y, w, h, r, fill):
        d.rounded_rectangle([P(x, y), P(x + w, y + h)], radius=r * s, fill=fill)

    def line(x1, y1, x2, y2, w, fill):
        d.line([P(x1, y1), P(x2, y2)], fill=fill, width=max(1, round(w * s)))
        for (x, y) in ((x1, y1), (x2, y2)):  # round caps
            r = w * s / 2
            cx, cy = P(x, y)
            d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=fill)

    # finial, beam, stem, base
    cx, cy = P(32, 8)
    d.ellipse([cx - 3.5 * s, cy - 3.5 * s, cx + 3.5 * s, cy + 3.5 * s], fill=ink)
    rrect(7, 12, 50, 6, 3, ink)
    rrect(28.5, 15, 7, 36, 2, ink)
    rrect(19, 49, 26, 6, 3, ink)
    # strings
    for (x1, y1, x2, y2) in ((12, 18, 6, 34), (12, 18, 18, 34), (52, 18, 46, 31), (52, 18, 58, 31)):
        line(x1, y1, x2, y2, 2.6, ink)
    # left pan: lower half-disc
    d.pieslice([P(4, 26), P(20, 42)], start=0, end=180, fill=ink)
    # right pan: chat bubble (the one accent)
    rrect(44, 31, 16, 11, 4, accent)
    d.polygon([P(48, 41), P(46.5, 46), P(52, 41.5)], fill=accent)


def _jaali(img: Image.Image, cell: float, alpha: int) -> None:
    """Faint eight-point lattice (two squares + connectors) over the whole image."""
    over = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(over)
    col = (BONE[0], BONE[1], BONE[2], alpha)
    w = max(1, round(cell / 34))
    half = cell * 0.18
    n = int(img.size[0] / cell) + 2
    for i in range(-1, n):
        for j in range(-1, n):
            cx, cy = i * cell + cell / 2, j * cell + cell / 2
            d.polygon([(cx - half, cy - half), (cx + half, cy - half), (cx + half, cy + half), (cx - half, cy + half)], outline=col, width=w)
            r = half * 1.414
            d.polygon([(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)], outline=col, width=w)
            d.line([(cx, cy - r), (cx, cy - cell / 2)], fill=col, width=w)
            d.line([(cx, cy + r), (cx, cy + cell / 2)], fill=col, width=w)
            d.line([(cx - r, cy), (cx - cell / 2, cy)], fill=col, width=w)
            d.line([(cx + r, cy), (cx + cell / 2, cy)], fill=col, width=w)
    img.alpha_composite(over)


def _render(size: int, *, bg=None, jaali=False, rounded=0.0, mark_frac=0.62,
            ink=BONE, accent=ACCENT_ON_GREEN, gradient=False) -> Image.Image:
    big = size * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    if bg is not None:
        base = Image.new("RGBA", (big, big), bg)
        if gradient:  # soft top-left light → deep bottom
            g = Image.new("RGBA", (big, big))
            gd = ImageDraw.Draw(g)
            for y in range(big):
                t = y / big
                c = tuple(round(GREEN[k] * (1 - t) + GREEN_DEEP[k] * t) for k in range(3)) + (255,)
                gd.line([(0, y), (big, y)], fill=c)
            base = g
        if jaali:
            _jaali(base, cell=big / 4.2, alpha=26)
        if rounded:
            mask = Image.new("L", (big, big), 0)
            ImageDraw.Draw(mask).rounded_rectangle([0, 0, big - 1, big - 1], radius=big * rounded, fill=255)
            img.paste(base, (0, 0), mask)
        else:
            img = base
    if mark_frac > 0:
        m = big * mark_frac
        s = m / 64
        _mark(ImageDraw.Draw(img), (big - m) / 2, (big - m) / 2 + s * 1.5, s, ink, accent)
    return img.resize((size, size), Image.LANCZOS)


def save(img: Image.Image, *parts: str, rgb=False) -> None:
    path = os.path.join(ROOT, *parts)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    (img.convert("RGB") if rgb else img).save(path, optimize=True)
    print("wrote", os.path.relpath(path, ROOT))


def main() -> None:
    res = ("android", "app", "src", "main", "res")
    dens = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}

    for name, f in dens.items():
        # Legacy (pre-Android 8) launcher: rounded green tile with jaali + mark.
        save(_render(round(48 * f), bg=GREEN, jaali=True, rounded=0.22, mark_frac=0.62, gradient=True),
             *res, f"mipmap-{name}", "ic_launcher.png")
        # Adaptive icon layers (108dp canvas, mark inside the 66dp safe zone).
        save(_render(round(108 * f), bg=GREEN, jaali=True, mark_frac=0.0, gradient=True),
             *res, f"mipmap-{name}", "ic_launcher_background.png")
        save(_render(round(108 * f), mark_frac=0.44),
             *res, f"mipmap-{name}", "ic_launcher_foreground.png")
        save(_render(round(108 * f), mark_frac=0.44, ink=(255, 255, 255, 255), accent=(255, 255, 255, 255)),
             *res, f"mipmap-{name}", "ic_launcher_monochrome.png")
        # Splash mark (96dp) shown centred on the green launch background.
        save(_render(round(96 * f), mark_frac=1.0), *res, f"drawable-{name}", "splash_mark.png")

    # iOS AppIcon set: square, no transparency (Apple rounds the corners).
    ios = ("ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")
    contents = json.load(open(os.path.join(ROOT, *ios, "Contents.json"), encoding="utf-8"))
    for entry in contents["images"]:
        fn = entry.get("filename")
        if not fn:
            continue
        pts = float(entry["size"].split("x")[0])
        scale = int(entry["scale"].rstrip("x"))
        px = round(pts * scale)
        save(_render(px, bg=GREEN, jaali=True, mark_frac=0.6, gradient=True), *ios, fn, rgb=True)

    # iOS launch image (mark only; the storyboard paints the green).
    li = ("ios", "Runner", "Assets.xcassets", "LaunchImage.imageset")
    for scale, fn in ((1, "LaunchImage.png"), (2, "LaunchImage@2x.png"), (3, "LaunchImage@3x.png")):
        save(_render(96 * scale, mark_frac=1.0), *li, fn)

    # A large preview for review.
    save(_render(512, bg=GREEN, jaali=True, rounded=0.22, mark_frac=0.62, gradient=True),
         "design-refs", "logo-concepts", "app-icon-preview.png")


if __name__ == "__main__":
    main()
