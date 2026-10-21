"""
Module 7 — distinct promotional-ad LAYOUT renderers (Pillow).

Each `layout_*` function is a **structurally different** composition (not just a
recolor): where the headline/product/badges sit, whether there's a podium, a
frame, a hard split, or lots of whitespace. A StyleTemplate's `layout_key`
chooses the renderer and its `colors` palette drives the look — so selecting
different styles per request yields genuinely different-looking output in stub
(composite) mode, mirroring the variation the real Gemini image path produces.

All renderers share the drawing primitives at the top and take the same args:
    (photo_bytes, name, category, campaign, price, highlight, shop, contact, colors)
and return PNG bytes at 1080x1080.
"""

import io
import os
import re

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

S = 1080

# --- palette helpers ---------------------------------------------------------


def _hex(h: str):
    h = str(h).lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def _mix(c1, c2, t: float):
    return tuple(int(round(a + (b - a) * t)) for a, b in zip(c1, c2))


# --- fonts -------------------------------------------------------------------

_FONT_BOLD = [
    r"C:\Windows\Fonts\arialbd.ttf", r"C:\Windows\Fonts\segoeuib.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
]
_FONT_REG = [
    r"C:\Windows\Fonts\arial.ttf", r"C:\Windows\Fonts\segoeui.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/System/Library/Fonts/Supplemental/Arial.ttf",
]
_font_cache: dict = {}


def _font(size: int, bold: bool = False):
    key = (bold, size)
    if key in _font_cache:
        return _font_cache[key]
    for path in (_FONT_BOLD if bold else _FONT_REG):
        if os.path.exists(path):
            f = ImageFont.truetype(path, size)
            _font_cache[key] = f
            return f
    f = ImageFont.load_default()
    _font_cache[key] = f
    return f


def _fit_font(draw, text, max_w, start, bold, min_size=22):
    size = start
    while size > min_size:
        f = _font(size, bold)
        if draw.textlength(text, font=f) <= max_w:
            return f
        size -= 3
    return _font(min_size, bold)


def _headline_font(draw, name, max_w, start, min_size, bold=True):
    words = name.split()
    size = start
    while size >= min_size:
        f = _font(size, bold)
        if all(draw.textlength(w, font=f) <= max_w for w in words):
            if len(_wrap(draw, name, f, max_w, 3)) <= 2:
                return f
        size -= 3
    return _font(min_size, bold)


def _wrap(draw, text, font, max_w, max_lines=3):
    words = text.split()
    lines, cur = [], ""
    for w in words:
        trial = f"{cur} {w}".strip()
        if draw.textlength(trial, font=font) <= max_w or not cur:
            cur = trial
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    if len(lines) > max_lines:
        lines = lines[:max_lines]
        lines[-1] = lines[-1].rstrip(".") + "…"
    return lines


def _th(draw, text, font):
    b = draw.textbbox((0, 0), text, font=font)
    return b[3] - b[1]


def _center(draw, text, font, cx, y, fill):
    w = draw.textlength(text, font=font)
    draw.text((cx - w / 2, y - draw.textbbox((0, 0), text, font=font)[1]), text, font=font, fill=fill)


def _tracked(draw, text, font, x, y, fill, spacing=6):
    for ch in text:
        draw.text((x, y), ch, font=font, fill=fill)
        x += draw.textlength(ch, font=font) + spacing
    return x


def _tracked_w(draw, text, font, spacing=6):
    if not text:
        return 0
    return sum(draw.textlength(ch, font=font) + spacing for ch in text) - spacing


def _tracked_center(draw, text, font, cx, y, fill, spacing=6):
    w = _tracked_w(draw, text, font, spacing)
    _tracked(draw, text, font, cx - w / 2, y, fill, spacing)


# --- shapes / effects --------------------------------------------------------


def _dot_grid(base, x0, y0, cols, rows, gap, r, color, alpha=90):
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for i in range(cols):
        for j in range(rows):
            cx, cy = x0 + i * gap, y0 + j * gap
            d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(*color, alpha))
    base.alpha_composite(layer)


def _soft_shadow(base, box, blur=18, alpha=120):
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).ellipse(box, fill=(0, 0, 0, alpha))
    base.alpha_composite(layer.filter(ImageFilter.GaussianBlur(blur)))


def _knockout(photo):
    """Uniform light OR dark background -> transparent (product cut-out)."""
    p = photo.convert("RGB")
    arr = np.asarray(p).astype(np.float32)
    h, w, _ = arr.shape
    k = max(8, min(h, w) // 20)
    corners = np.concatenate([
        arr[:k, :k].reshape(-1, 3), arr[:k, -k:].reshape(-1, 3),
        arr[-k:, :k].reshape(-1, 3), arr[-k:, -k:].reshape(-1, 3),
    ])
    bg = corners.mean(0)
    if corners.std(0).mean() > 26 or not (bg.mean() > 200 or bg.mean() < 60):
        return None
    dist = np.sqrt(((arr - bg) ** 2).sum(2))
    alpha = np.clip((dist - 32) * 8, 0, 255).astype(np.uint8)
    im = Image.fromarray(np.dstack([np.asarray(p), alpha]), "RGBA")
    bbox = im.getbbox()
    return im.crop(bbox) if bbox else im


def _load_photo(photo_bytes):
    if not photo_bytes:
        return None
    try:
        return Image.open(io.BytesIO(photo_bytes)).convert("RGB")
    except Exception:  # noqa: BLE001
        return None


def _hero_on_podium(base, photo, cx, bottom_y, max_w, max_h, brand):
    """Knocked-out product standing on a podium; else a clean white card."""
    ko = _knockout(photo)
    if ko is not None:
        fitted = ImageOps.contain(ko, (max_w, max_h))
        rx = int(fitted.width * 0.62)
        _soft_shadow(base, [cx - rx, bottom_y - 26, cx + rx, bottom_y + 46], 22, 120)
        d = ImageDraw.Draw(base)
        d.ellipse([cx - rx, bottom_y - 34, cx + rx, bottom_y + 30], fill=(*_mix(brand, (255, 255, 255), 0.15), 255))
        d.ellipse([cx - rx, bottom_y - 60, cx + rx, bottom_y + 4], fill=(*brand, 255))
        d.ellipse([cx - int(rx * 0.9), bottom_y - 54, cx + int(rx * 0.9), bottom_y - 2], fill=(*_mix(brand, (0, 0, 0), 0.18), 255))
        base.alpha_composite(fitted.convert("RGBA"), (cx - fitted.width // 2, (bottom_y - 26) - fitted.height))
    else:
        _hero_card(base, photo, cx, bottom_y, max_w, max_h)


def _hero_card(base, photo, cx, bottom_y, max_w, max_h):
    pad = 26
    fitted = ImageOps.contain(photo.convert("RGB"), (max_w - 2 * pad, max_h - 2 * pad))
    cw, ch = fitted.width + 2 * pad, fitted.height + 2 * pad
    box = [cx - cw // 2, bottom_y - ch, cx + cw // 2, bottom_y]
    _soft_shadow(base, [box[0] + 16, box[1] + 20, box[2] + 16, box[3] + 20], 26, 110)
    card = Image.new("RGBA", (cw, ch), (255, 255, 255, 255))
    mask = Image.new("L", (cw, ch), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, cw, ch], radius=28, fill=255)
    card.paste(fitted.convert("RGB"), (pad, pad))
    base.paste(card, (box[0], box[1]), mask)


def _hero_contain(base, photo, cx, cy, max_w, max_h, shadow=True):
    """Photo contained (no card), soft shadow — for framed/minimal layouts."""
    ko = _knockout(photo)
    src = ko if ko is not None else photo.convert("RGB")
    fitted = ImageOps.contain(src, (max_w, max_h))
    if shadow:
        _soft_shadow(base, [cx - fitted.width // 2 + 14, cy + fitted.height // 2 - 30,
                            cx + fitted.width // 2 + 14, cy + fitted.height // 2 + 24], 24, 90)
    base.alpha_composite(fitted.convert("RGBA"), (cx - fitted.width // 2, cy - fitted.height // 2))


def _find_discount(text):
    m = re.search(r"(\d{1,3})\s*%", text or "")
    if m and 1 <= int(m.group(1)) <= 99:
        return int(m.group(1))
    return None


def _badge_lines(campaign, highlight):
    d = _find_discount(f"{campaign} {highlight}")
    if d:
        return ["UP TO", f"{d}%", "OFF"]
    low = (campaign or "").lower()
    if any(w in low for w in ("flash", "clearance")):
        return ["FLASH", "SALE"]
    if any(w in low for w in ("sale", "discount", "off", "promo")):
        return ["BIG", "SALE"]
    if any(w in low for w in ("new", "launch", "arrival")):
        return ["JUST", "IN"]
    if any(w in low for w in ("eid", "festive", "ramadan", "season", "holiday", "year", "independence")):
        return ["SPECIAL", "OFFER"]
    return None


def _glossy_badge(base, cx, cy, r, color, lines):
    _soft_shadow(base, [cx - r, cy - r + 10, cx + r, cy + r + 10], 12, 110)
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(*color, 255))
    d.ellipse([cx - r + 12, cy - r + 12, cx + r - 12, cy + r - 12], outline=(255, 255, 255, 150), width=3)
    gloss = Image.new("RGBA", base.size, (0, 0, 0, 0))
    ImageDraw.Draw(gloss).ellipse([cx - r * 0.75, cy - r * 0.9, cx + r * 0.1, cy - r * 0.05], fill=(255, 255, 255, 70))
    layer.alpha_composite(gloss.filter(ImageFilter.GaussianBlur(14)))
    base.alpha_composite(layer)
    d2 = ImageDraw.Draw(base)
    sizes = [int(r * 0.34), int(r * 0.82), int(r * 0.34)]
    fonts, hs = [], []
    for i, ln in enumerate(lines):
        f = _fit_font(d2, ln, int(r * 1.5), sizes[i] if i < len(sizes) else int(r * 0.4), True, 16)
        fonts.append(f)
        hs.append(_th(d2, ln, f))
    y = cy - (sum(hs) + 6 * (len(lines) - 1)) // 2
    for ln, f, h in zip(lines, fonts, hs):
        _center(d2, ln, f, cx, y, (255, 255, 255))
        y += h + 6


def _price_tag(base, cx, cy, price, accent, ink):
    d = ImageDraw.Draw(base)
    big, lf = str(price), _font(30, True)
    bf = _fit_font(d, big, 240, 76, True, 34)
    bw, lw = d.textlength(big, font=bf), d.textlength("Rs", font=lf)
    w = int(lw + 14 + bw + 60)
    h = int(max(_th(d, big, bf), 40) + 36)
    box = [cx - w // 2, cy - h // 2, cx + w // 2, cy + h // 2]
    _soft_shadow(base, [box[0] + 6, box[1] + 8, box[2] + 6, box[3] + 8], 10, 90)
    d.rounded_rectangle(box, radius=h // 2, fill=(*accent, 255))
    d.text((box[0] + 30, cy - _th(d, "Rs", lf) // 2 - d.textbbox((0, 0), "Rs", font=lf)[1] - 6), "Rs", font=lf, fill=ink)
    d.text((box[0] + 30 + lw + 14, cy - _th(d, big, bf) // 2 - d.textbbox((0, 0), big, font=bf)[1]), big, font=bf, fill=ink)


def _pill(base, cx, cy, text, font, fill, txt, pad_x=34, pad_y=18):
    d = ImageDraw.Draw(base)
    tw, thh = d.textlength(text, font=font), _th(d, text, font)
    w, h = int(tw + pad_x * 2), int(thh + pad_y * 2)
    d.rounded_rectangle([cx - w // 2, cy - h // 2, cx + w // 2, cy + h // 2], radius=h // 2, fill=fill)
    _center(d, text, font, cx, cy - thh // 2, txt)


def _footer(base, ink, cta, contact, shop):
    d = ImageDraw.Draw(base)
    d.rectangle([0, S - 96, S, S], fill=(*_mix(ink, (0, 0, 0), 0.25), 255))
    _pill(base, 150, S - 48, "Order Now", _font(30, True), (*cta, 255), (255, 255, 255))
    if contact and contact.strip():
        d.text((300, S - 78), "Call to order / Free Home Delivery", font=_font(20), fill=(210, 210, 210))
        d.text((300, S - 50), contact.strip()[:24], font=_font(30, True), fill=(255, 255, 255))
    else:
        d.text((300, S - 62), (shop or "Tijara").strip()[:30], font=_font(24), fill=(220, 220, 220))


def _brand_header(base, shop, ink, panel, accent, on_light=True):
    d = ImageDraw.Draw(base)
    tc = ink if on_light else (255, 255, 255)
    d.ellipse([70, 66, 110, 106], fill=(*accent, 255))
    d.ellipse([80, 76, 100, 96], fill=(*panel, 255))
    d.text((124, 70), (shop or "Your Shop")[:22], font=_font(30, True), fill=tc)
    d.text((124, 104), "Quality • Value • Trust", font=_font(18), fill=_mix(tc, panel, 0.35) if on_light else (230, 230, 230))


def _pal(colors):
    return {k: _hex(colors.get(k, d)) for k, d in
            (("brand", "#1f9d55"), ("panel", "#eef6ee"), ("accent", "#f5a201"),
             ("cta", "#f5a201"), ("ink", "#123a22"))}


def _finish(img):
    out = io.BytesIO()
    img.convert("RGB").save(out, format="PNG", optimize=True)
    return out.getvalue()


# ============================================================================
# LAYOUT 1 — PODIUM: product on a pedestal, diagonal studio, badge + price.
# ============================================================================
def layout_podium(photo_bytes, name, category, campaign, price, highlight, shop, contact, colors):
    c = _pal(colors)
    img = Image.new("RGBA", (S, S), (*c["panel"], 255))
    diag = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(diag).polygon([(S * 0.54, 0), (S, 0), (S, S), (S * 0.42, S)], fill=(*c["brand"], 255))
    img.alpha_composite(diag)
    _dot_grid(img, 60, 560, 6, 6, 26, 4, c["ink"], 55)
    _dot_grid(img, S - 190, 300, 6, 6, 26, 4, (255, 255, 255), 110)
    _brand_header(img, shop, c["ink"], c["panel"], c["accent"], on_light=True)
    dr = ImageDraw.Draw(img)
    _tracked(dr, "FOLLOW US ON", _font(18, True), S - 340, 74, (255, 255, 255), 3)
    for i in range(3):
        bx = S - 210 + i * 52
        dr.ellipse([bx, 104, bx + 40, 144], fill=(255, 255, 255, 235))
        dr.ellipse([bx + 12, 116, bx + 28, 132], outline=c["brand"], width=3)
    hx, hy = 70, 200
    eb = (campaign or "Special Offer").strip().upper()
    ef = _font(28)
    while eb and _tracked_w(dr, eb, ef, 4) > 470:
        eb = eb.rsplit(" ", 1)[0] if " " in eb else eb[:-1]
    _tracked(dr, eb, ef, hx, hy, c["accent"], 4)
    hy += 54
    nm = (name or "Product").strip().upper()
    nf = _headline_font(dr, nm, 470, 90, 40)
    for ln in _wrap(dr, nm, nf, 470, 2):
        dr.text((hx, hy), ln, font=nf, fill=c["ink"])
        hy += _th(dr, ln, nf) + 14
    sub = (highlight or f"Best {category or 'deal'} for you!").strip()
    for ln in _wrap(dr, sub, _font(28), 470, 2):
        dr.text((hx, hy + 6), ln, font=_font(28), fill=_mix(c["ink"], c["panel"], 0.28))
        hy += _th(dr, ln, _font(28)) + 8
    photo = _load_photo(photo_bytes)
    if photo:
        _hero_on_podium(img, photo, int(S * 0.68), 820, 430, 440, c["brand"])
    lines = _badge_lines(campaign, highlight)
    if lines:
        _glossy_badge(img, S - 210, 500, 120, c["accent"], lines)
    if price:
        _price_tag(img, int(S * 0.68) - 150, 780, price, c["accent"], c["ink"])
    _footer(img, c["ink"], c["cta"], contact, shop)
    return _finish(img)


# ============================================================================
# LAYOUT 2 — SPLIT: hard vertical colour block, product fills one half,
# big headline block on the other. Editorial, no podium.
# ============================================================================
def layout_split(photo_bytes, name, category, campaign, price, highlight, shop, contact, colors):
    c = _pal(colors)
    img = Image.new("RGBA", (S, S), (*c["panel"], 255))
    dr = ImageDraw.Draw(img)
    dr.rectangle([S // 2, 0, S, S], fill=(*c["brand"], 255))
    dr.rectangle([S // 2 - 10, 0, S // 2 + 10, S], fill=(*c["accent"], 255))
    _brand_header(img, shop, c["ink"], c["panel"], c["accent"], on_light=True)
    hx = 70
    _tracked(dr, (campaign or "Offer").strip().upper()[:22], _font(30, True), hx, 250, c["accent"], 3)
    nm = (name or "Product").strip().upper()
    nf = _headline_font(dr, nm, 420, 108, 46)
    y = 320
    for ln in _wrap(dr, nm, nf, 420, 2):
        dr.text((hx, y), ln, font=nf, fill=c["ink"])
        y += _th(dr, ln, nf) + 12
    sub = (highlight or f"Premium {category or 'quality'}").strip()
    for ln in _wrap(dr, sub, _font(30), 430, 2):
        dr.text((hx, y + 8), ln, font=_font(30), fill=_mix(c["ink"], c["panel"], 0.3))
        y += _th(dr, ln, _font(30)) + 8
    if price:
        _price_tag(img, hx + 140, y + 90, price, c["accent"], c["ink"])
    photo = _load_photo(photo_bytes)
    if photo:
        _hero_contain(img, photo, int(S * 0.75), int(S * 0.52), 470, 620)
    lines = _badge_lines(campaign, highlight)
    if lines:
        _glossy_badge(img, S - 170, 200, 110, c["accent"], lines)
    _pill(img, int(S * 0.75), S - 90, "Order Now", _font(30, True), (*c["cta"], 255), (255, 255, 255))
    if contact and contact.strip():
        _tracked_center(dr, contact.strip()[:22], _font(24, True), int(S * 0.75), S - 150, (255, 255, 255), 2)
    return _finish(img)


# ============================================================================
# LAYOUT 3 — MINIMAL: vast whitespace, small centered product, thin type.
# ============================================================================
def layout_minimal(photo_bytes, name, category, campaign, price, highlight, shop, contact, colors):
    c = _pal(colors)
    bg = _mix(c["panel"], (255, 255, 255), 0.4)
    img = Image.new("RGBA", (S, S), (*bg, 255))
    dr = ImageDraw.Draw(img)
    # thin top + bottom rules
    dr.line([90, 150, S - 90, 150], fill=(*_mix(c["ink"], bg, 0.6), 255), width=2)
    _tracked_center(dr, (shop or "Your Shop").strip().upper()[:26], _font(26, True), S // 2, 96, c["ink"], 6)
    _tracked_center(dr, (campaign or "New").strip().upper()[:24], _font(24), S // 2, 190, c["accent"], 8)
    photo = _load_photo(photo_bytes)
    if photo:
        _hero_contain(img, photo, S // 2, 520, 430, 430)
    nm = (name or "Product").strip()
    nf = _headline_font(dr, nm, 720, 84, 40, bold=False)
    y = 760
    for ln in _wrap(dr, nm, nf, 760, 2):
        _center(dr, ln, nf, S // 2, y, c["ink"])
        y += _th(dr, ln, nf) + 10
    sub = (highlight or category or "").strip()
    if sub:
        _center(dr, sub[:48], _font(26), S // 2, y + 6, _mix(c["ink"], bg, 0.35))
        y += 44
    if price:
        _center(dr, f"Rs {price}", _font(40, True), S // 2, y + 10, c["accent"])
        y += 60
    dr.line([90, S - 130, S - 90, S - 130], fill=(*_mix(c["ink"], bg, 0.6), 255), width=2)
    _tracked_center(dr, ("Order Now" + ("  •  " + contact.strip()[:18] if contact and contact.strip() else "")).upper(),
                    _font(22, True), S // 2, S - 90, c["ink"], 3)
    return _finish(img)


# ============================================================================
# LAYOUT 4 — POSTER: giant headline dominates the top; product + big badge below.
# ============================================================================
def layout_poster(photo_bytes, name, category, campaign, price, highlight, shop, contact, colors):
    c = _pal(colors)
    img = Image.new("RGBA", (S, S), (*c["brand"], 255))
    dr = ImageDraw.Draw(img)
    # angled accent band behind the headline
    band = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(band).polygon([(0, 0), (S, 0), (S, 300), (0, 380)], fill=(*_mix(c["brand"], (0, 0, 0), 0.22), 255))
    img.alpha_composite(band)
    _dot_grid(img, S - 240, 470, 7, 5, 26, 4, (255, 255, 255), 90)
    _brand_header(img, shop, c["ink"], c["panel"], c["accent"], on_light=False)
    _tracked(dr, (campaign or "Sale").strip().upper()[:24], _font(30, True), 70, 250, c["accent"], 4)
    nm = (name or "Product").strip().upper()
    nf = _fit_font(dr, max(nm.split(), key=len) if nm.split() else nm, 940, 150, True, 70)
    y = 300
    for ln in _wrap(dr, nm, nf, 960, 2):
        dr.text((70, y), ln, font=nf, fill=(255, 255, 255))
        y += _th(dr, ln, nf) + 8
    sub = (highlight or f"Best {category or 'deal'} in town!").strip()
    dr.text((72, y + 6), sub[:44], font=_font(30), fill=(235, 235, 235))
    photo = _load_photo(photo_bytes)
    if photo:
        _hero_contain(img, photo, int(S * 0.36), int(S * 0.72), 440, 420)
    lines = _badge_lines(campaign, highlight) or ["BIG", "SALE"]
    _glossy_badge(img, int(S * 0.74), int(S * 0.62), 150, c["accent"], lines)
    if price:
        _price_tag(img, int(S * 0.74), int(S * 0.62) + 190, price, c["accent"], c["ink"])
    _pill(img, int(S * 0.74), S - 90, "Order Now", _font(30, True), (*c["cta"], 255), (255, 255, 255))
    if contact and contact.strip():
        _tracked(dr, contact.strip()[:20], _font(22, True), 70, S - 100, (255, 255, 255), 2)
    return _finish(img)


# ============================================================================
# LAYOUT 5 — FRAME: symmetric, product centered inside a decorative border.
# ============================================================================
def layout_frame(photo_bytes, name, category, campaign, price, highlight, shop, contact, colors):
    c = _pal(colors)
    img = Image.new("RGBA", (S, S), (*c["panel"], 255))
    dr = ImageDraw.Draw(img)
    # double ornamental border
    dr.rectangle([46, 46, S - 46, S - 46], outline=(*c["accent"], 255), width=6)
    dr.rectangle([70, 70, S - 70, S - 70], outline=(*_mix(c["accent"], c["panel"], 0.4), 255), width=2)
    for (cx, cy) in [(70, 70), (S - 70, 70), (70, S - 70), (S - 70, S - 70)]:
        dr.ellipse([cx - 12, cy - 12, cx + 12, cy + 12], fill=(*c["accent"], 255))
    _tracked_center(dr, (shop or "Your Shop").strip().upper()[:24], _font(26, True), S // 2, 120, c["ink"], 5)
    _tracked_center(dr, (campaign or "Special").strip().upper()[:22], _font(24), S // 2, 176, c["accent"], 6)
    photo = _load_photo(photo_bytes)
    if photo:
        _hero_contain(img, photo, S // 2, 500, 470, 420)
    nm = (name or "Product").strip().upper()
    nf = _headline_font(dr, nm, 760, 82, 40)
    y = 760
    for ln in _wrap(dr, nm, nf, 760, 2):
        _center(dr, ln, nf, S // 2, y, c["ink"])
        y += _th(dr, ln, nf) + 10
    sub = (highlight or f"Premium {category or 'quality'}").strip()
    _center(dr, sub[:46], _font(28), S // 2, y + 4, _mix(c["ink"], c["panel"], 0.3))
    y += 52
    if price:
        _pill(img, S // 2 - 120, y + 40, f"Rs {price}", _font(38, True), (*c["accent"], 255), c["ink"])
    _pill(img, S // 2 + 120, y + 40, "Order Now", _font(30, True), (*c["cta"], 255), (255, 255, 255))
    if contact and contact.strip():
        _tracked_center(dr, contact.strip()[:22], _font(22, True), S // 2, S - 96, c["ink"], 2)
    return _finish(img)


LAYOUTS = {
    "podium": layout_podium,
    "split": layout_split,
    "minimal": layout_minimal,
    "poster": layout_poster,
    "frame": layout_frame,
}


def _overlay_logo(png_bytes: bytes, logo_bytes: bytes) -> bytes:
    """Overlay the retailer's logo (Module 7 branding) in a CONSISTENT corner —
    bottom-right, above the footer strip — at a subtle, non-intrusive size, on a
    soft translucent rounded chip so it stays legible on any background. Applied
    uniformly across every layout so branding sits in the same place each time.
    Best-effort: a bad/unreadable logo just returns the original image unchanged."""
    try:
        base = Image.open(io.BytesIO(png_bytes)).convert("RGBA")
        logo = Image.open(io.BytesIO(logo_bytes)).convert("RGBA")
    except Exception:
        return png_bytes

    box = 116  # max logo dimension (~11% of the 1080 canvas) — deliberately subtle
    pad = 15
    margin_x = 40
    footer_h = 96  # most layouts draw a footer strip in the bottom 96px
    gap = 20

    fitted = ImageOps.contain(logo, (box, box))
    lw, lh = fitted.size
    chip_w, chip_h = lw + pad * 2, lh + pad * 2
    x = S - margin_x - chip_w
    y = S - footer_h - gap - chip_h

    # Soft drop shadow (blurred rounded rect) so the chip lifts off the artwork.
    shadow = Image.new("RGBA", base.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [x + 3, y + 6, x + chip_w + 3, y + chip_h + 6], radius=24, fill=(0, 0, 0, 90)
    )
    base.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(12)))

    # Translucent white chip backing.
    chip = Image.new("RGBA", (chip_w, chip_h), (0, 0, 0, 0))
    ImageDraw.Draw(chip).rounded_rectangle(
        [0, 0, chip_w - 1, chip_h - 1], radius=22, fill=(255, 255, 255, 224)
    )
    base.alpha_composite(chip, (x, y))
    base.alpha_composite(fitted, (x + pad, y + pad))

    out = io.BytesIO()
    base.convert("RGB").save(out, format="PNG", optimize=True)
    return out.getvalue()


def render_layout(layout_key, photo_bytes, name, category, campaign, price, highlight, shop, contact, colors, logo_bytes=None):
    fn = LAYOUTS.get(layout_key, layout_podium)
    png = fn(photo_bytes, name, category, campaign, price, highlight, shop, contact, colors)
    if logo_bytes:
        png = _overlay_logo(png, logo_bytes)
    return png


# ============================================================================
# BUNDLE COLLAGE (Module 8) — combines the REAL photos of several products into
# one poster (side-by-side / 2x2 grid) with a combined bundle price. This is a
# deterministic composite, NOT an AI scene: we never ask an image model to fuse
# multiple real product photos together (unreliable), per the Module 8 brief.
# ============================================================================


def _product_card(base, box, photo_bytes, name, colors):
    """Draw one product tile: a rounded white card with the product photo (or a
    coloured name-card fallback) and the product name on a strip beneath it.
    `colors` is the raw StyleTemplate hex dict; normalise it to RGB via _pal."""
    c = _pal(colors)
    x0, y0, x1, y1 = [int(v) for v in box]
    w, h = x1 - x0, y1 - y0
    strip_h = max(46, h // 6)
    photo = _load_photo(photo_bytes)

    card = Image.new("RGBA", (w, h), (255, 255, 255, 255))
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, w - 1, h - 1], radius=26, fill=255)
    cd = ImageDraw.Draw(card)

    photo_h = h - strip_h
    if photo is not None:
        ko = _knockout(photo)
        src = ko if ko is not None else photo.convert("RGB")
        pad = 18
        fitted = ImageOps.contain(src.convert("RGBA"), (w - 2 * pad, photo_h - 2 * pad))
        card.alpha_composite(fitted, (w // 2 - fitted.width // 2, pad + (photo_h - 2 * pad - fitted.height) // 2))
    else:
        # No photo: a tinted panel with the product initial, so the tile still reads.
        cd.rectangle([0, 0, w, photo_h], fill=(*_mix(c["panel"], (255, 255, 255), 0.4), 255))
        init = (name or "?").strip()[:1].upper()
        bf = _font(int(photo_h * 0.4), True)
        _center(cd, init, bf, w // 2, photo_h // 2 - int(photo_h * 0.2), _mix(c["brand"], c["panel"], 0.2))

    # Name strip.
    cd.rectangle([0, photo_h, w, h], fill=(*c["brand"], 255))
    nm = (name or "Item").strip()
    nf = _fit_font(cd, nm, w - 28, int(strip_h * 0.5), True, 18)
    _center(cd, nm, nf, w // 2, photo_h + (strip_h - _th(cd, nm, nf)) // 2, (255, 255, 255))

    _soft_shadow(base, [x0 + 8, y0 + 12, x1 + 8, y1 + 12], 22, 90)
    base.paste(card, (x0, y0), mask)


def render_bundle_collage(
    photos, names, bundle_name, price, campaign, instructions, shop, contact, colors,
    logo_bytes=None,
):
    """Render a bundle promo poster from the real product photos. `photos` and
    `names` are parallel lists; up to 4 tiles are shown (a 4th "+N more" tile
    summarises any extras). Returns PNG bytes (1080x1080). The retailer's logo
    (Module 7 branding) is overlaid in the same consistent corner as every other
    layout when provided."""
    c = _pal(colors)
    img = Image.new("RGBA", (S, S), (*c["panel"], 255))
    # Corner colour wedge + dot texture for depth.
    diag = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(diag).polygon([(0, 0), (S * 0.42, 0), (0, S * 0.30)], fill=(*c["brand"], 255))
    img.alpha_composite(diag)
    _dot_grid(img, S - 200, 150, 6, 5, 26, 4, c["brand"], 45)
    dr = ImageDraw.Draw(img)

    _brand_header(img, shop, c["ink"], c["panel"], c["accent"], on_light=True)

    # Eyebrow + bundle headline.
    hx, hy = 70, 180
    eb = (campaign or "Combo Deal").strip().upper()
    ef = _font(28, True)
    while eb and _tracked_w(dr, eb, ef, 4) > 620:
        eb = eb.rsplit(" ", 1)[0] if " " in eb else eb[:-1]
    _pill(img, hx + _tracked_w(dr, eb, ef, 4) // 2 + 20, hy + 16, "BUNDLE", _font(22, True), (*c["accent"], 255), c["ink"])
    hy += 52
    nm = (bundle_name or "Value Bundle").strip()
    nf = _headline_font(dr, nm, S - 140, 78, 40)
    for ln in _wrap(dr, nm, nf, S - 140, 2):
        dr.text((hx, hy), ln, font=nf, fill=c["ink"])
        hy += _th(dr, ln, nf) + 10

    # Sub line: how many items.
    total = len(names)
    sub = f"{total} products, one price" if total else "Save more together"
    if instructions and instructions.strip():
        sub = instructions.strip()
    for ln in _wrap(dr, sub, _font(26), S - 140, 1):
        dr.text((hx, hy + 4), ln, font=_font(26), fill=_mix(c["ink"], c["panel"], 0.3))
        hy += _th(dr, ln, _font(26)) + 6

    # --- product tile grid (cap at 4 tiles; a 4th tile summarises extras) ----
    tiles = list(zip(photos, names))
    extra = 0
    if len(tiles) > 4:
        extra = len(tiles) - 3
        tiles = tiles[:3] + [(None, f"+{extra} more")]
    n = max(1, len(tiles))
    cols = 1 if n == 1 else 2
    rows = (n + cols - 1) // cols

    region_top = max(hy + 24, 400)
    region_bottom = S - 220
    gap = 24
    margin = 70
    grid_w = S - 2 * margin
    grid_h = region_bottom - region_top
    cw = (grid_w - gap * (cols - 1)) // cols
    ch = (grid_h - gap * (rows - 1)) // rows

    for i, (ph, nm2) in enumerate(tiles):
        r, cix = divmod(i, cols)
        # Centre the last row if it isn't full.
        in_row = cols if (r < rows - 1) else (n - cols * (rows - 1))
        row_w = in_row * cw + (in_row - 1) * gap
        x0 = (S - row_w) // 2 + cix * (cw + gap)
        y0 = region_top + r * (ch + gap)
        _product_card(img, [x0, y0, x0 + cw, y0 + ch], ph, nm2, colors)

    # --- combined bundle price badge (sits above the footer) -----------------
    if price:
        _price_tag(img, S // 2, region_bottom + 62, price, c["accent"], c["ink"])
        _tracked_center(dr, "BUNDLE PRICE", _font(20, True), S // 2, region_bottom + 18, _mix(c["ink"], c["panel"], 0.25), 4)

    _footer(img, c["ink"], c["cta"], contact, shop)
    png = _finish(img)
    if logo_bytes:
        png = _overlay_logo(png, logo_bytes)
    return png
