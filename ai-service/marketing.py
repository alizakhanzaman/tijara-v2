"""
Module 7 — AI Marketing Content Generator (ai-service helpers).

  * Captions — deterministic stub (AI_STUB_MODE) + the Gemini prompt builder for
    the real path. Genuinely AI (real Gemini text) when a working key is set.

  * Promotional images — driven by the shared **StyleTemplate** library. Per
    request the ai-service selects a few relevant, DIVERSE styles (weighted-random
    rotation over the candidates Node fetches by category+event) and, for each
    design option, either:
      - **composite (stub, default today)**: renders a distinct Pillow LAYOUT
        (layouts.py) chosen by the style's `layout_key`, using its palette — so
        different styles give genuinely different-looking output (not recolors);
      - **gemini (real, primary once billing is enabled)**: sends the retailer's
        real product photo + a style-driven prompt to `gemini-2.5-flash-image`
        (image-to-image) — the actual AI path. Selected in main.py by
        `IMAGE_GEN_MODE`; the SAME style selection + prompt feeds both paths so
        they can't drift.

Images are returned to Node as base64 for the backend to upload to Cloudinary.
"""

import random
import re

import layouts


# ---------------------------------------------------------------------------
# Captions
# ---------------------------------------------------------------------------

_CAMPAIGN_TEMPLATES = {
    "discount": [
        "🔥 Big savings on {name}! Limited-time {campaign} — grab yours before it's gone. {tag}",
        "Don't miss out 💸 {name} is now on {campaign}. Quality you trust, at a price you'll love. {tag}",
        "{name} — same great {category}, now for less. Shop the {campaign} today! {tag}",
    ],
    "launch": [
        "✨ Introducing {name}! Fresh in store and ready for you. {tag}",
        "New arrival alert 🚀 {name} has landed. Be the first to try it. {tag}",
        "Say hello to {name} 👋 — the {category} you've been waiting for. {tag}",
    ],
    "festive": [
        "🎉 Celebrate the season with {name}! Perfect for every occasion. {tag}",
        "Make it special ✨ {name} brings the festive spirit to your day. {tag}",
        "This season, choose {name} — quality {category} for your celebrations. {tag}",
    ],
    "default": [
        "Meet {name} — quality {category} you can count on, every day. {tag}",
        "Looking for the best {category}? {name} has you covered. Order now! {tag}",
        "{name}: made for you. Great value, always in stock. {tag}",
    ],
}

_TAGLINES = ["#ShopLocal #Tijara", "DM to order today! 📲", "Available now — limited stock! 🛍️"]


def _campaign_bucket(campaign_type: str) -> str:
    c = (campaign_type or "").lower()
    if any(w in c for w in ("discount", "sale", "off", "clearance", "promo")):
        return "discount"
    if any(w in c for w in ("launch", "new", "arrival", "introduc")):
        return "launch"
    if any(w in c for w in ("festive", "eid", "ramadan", "holiday", "season", "celebrat")):
        return "festive"
    return "default"


def stub_captions(product_name, category, campaign_type, additional_instructions, n):
    """Deterministic, campaign-aware placeholder captions for AI_STUB_MODE."""
    templates = _CAMPAIGN_TEMPLATES[_campaign_bucket(campaign_type)]
    name = product_name.strip() or "our product"
    cat = (category or "product").strip().lower()
    camp = (campaign_type or "special offer").strip()
    hint = additional_instructions.strip() if additional_instructions else ""
    out = []
    for i in range(max(1, n)):
        caption = templates[i % len(templates)].format(
            name=name, campaign=camp, category=cat, tag=_TAGLINES[i % len(_TAGLINES)]
        )
        if hint:
            caption = f"{caption} ({hint})"
        out.append(caption)
    return out


def stub_bundle_captions(bundle_name, product_names, price, campaign_type, additional_instructions, n):
    """Deterministic combo captions for AI_STUB_MODE (bundle-aware)."""
    templates = _CAMPAIGN_TEMPLATES[_campaign_bucket(campaign_type)]
    combo = " + ".join(product_names) if product_names else "these favourites"
    name = (bundle_name or "our bundle").strip()
    camp = (campaign_type or "combo deal").strip()
    price_bit = f" — all for just Rs {price}" if price else ""
    hint = additional_instructions.strip() if additional_instructions else ""
    out = []
    for i in range(max(1, n)):
        base = templates[i % len(templates)].format(
            name=name, campaign=camp, category="bundle", tag=_TAGLINES[i % len(_TAGLINES)]
        )
        caption = f"{base} Get {combo} together{price_bit}."
        if hint:
            caption = f"{caption} ({hint})"
        out.append(caption)
    return out


def bundle_caption_prompt(bundle_name, product_names, price, campaign_type, additional_instructions, n):
    """Gemini prompt for BUNDLE captions — describes the combo, not one product."""
    combo = ", ".join(product_names) if product_names else "several products"
    extra = (
        f"\nCreative direction from the retailer: {additional_instructions}"
        if additional_instructions
        else ""
    )
    price_bit = f"\nCombined bundle price: Rs {price}" if price else ""
    return (
        "You are a social-media marketing copywriter for a Pakistani retail shop. "
        f"Write {n} distinct, ready-to-post promotional captions for a value BUNDLE "
        "(a combo of several products sold together at one price). Sell the combo and "
        "the value of buying them together, not any single item. Each caption should be "
        "short (1-2 sentences), engaging, include 1-2 emojis and a few hashtags, and be "
        "safe for Instagram/WhatsApp. Vary the tone across the options.\n"
        'Return JSON only: {"captions": [string, ...]} with exactly '
        f"{n} items.\n\n"
        f"Bundle name: {bundle_name}\nProducts in the bundle: {combo}{price_bit}\n"
        f"Campaign type: {campaign_type}{extra}"
    )


def render_bundle(style, photos, product_names, bundle_name, price, campaign, instructions, shop, contact,
                  brand_accent_color=None, logo_bytes=None):
    """Render one bundle collage option using the selected style's palette.
    Retailer branding (Module 7) is applied additively, exactly like the
    single-product composite: a valid brand accent colour overrides the palette's
    accent + CTA, and the logo is overlaid in the same consistent corner. Both
    absent → default StyleTemplate behaviour, unchanged."""
    colors = dict(style.get("colors") or {})
    if _is_hex(brand_accent_color):
        accent = str(brand_accent_color).strip()
        colors["accent"] = accent
        colors["cta"] = accent
    return layouts.render_bundle_collage(
        photos, product_names, bundle_name, price, campaign, instructions, shop, contact,
        colors, logo_bytes=logo_bytes,
    )


def stub_promotion_captions(product_name, category, discount_percent, original_price, discounted_price, campaign_type, additional_instructions, n):
    """Deterministic discount-aware captions for AI_STUB_MODE — reference the real
    percentage + was/now prices so the offline path proves the figures flow through."""
    name = (product_name or "our product").strip()
    pct = int(round(discount_percent or 0))
    hint = additional_instructions.strip() if additional_instructions else ""
    templates = [
        "🔥 {pct}% OFF {name}! Was Rs {was}, now just Rs {now}. Grab it before the deal ends! {tag}",
        "💸 Big savings on {name} — {pct}% off! Rs {was} → Rs {now}. Limited time only. {tag}",
        "Deal alert 🛍️ {name} is {pct}% OFF. Pay just Rs {now} (was Rs {was}). {tag}",
    ]
    out = []
    for i in range(max(1, n)):
        caption = templates[i % len(templates)].format(
            name=name, pct=pct, was=original_price, now=discounted_price,
            tag=_TAGLINES[i % len(_TAGLINES)],
        )
        if hint:
            caption = f"{caption} ({hint})"
        out.append(caption)
    return out


def promotion_caption_prompt(product_name, description, category, discount_percent, original_price, discounted_price, campaign_type, additional_instructions, n):
    """Gemini prompt for DISCOUNT captions — MUST reference the real figures."""
    extra = (
        f"\nCreative direction from the retailer: {additional_instructions}"
        if additional_instructions
        else ""
    )
    pct = int(round(discount_percent or 0))
    return (
        "You are a social-media marketing copywriter for a Pakistani retail shop. "
        f"Write {n} distinct, ready-to-post promotional captions for a LIMITED-TIME "
        f"DISCOUNT on the product below. The discount is {pct}% OFF: the original price "
        f"is Rs {original_price} and the discounted price is Rs {discounted_price}. "
        "Make the discount and the savings the hero — each caption MUST clearly state "
        "the percentage off, and ideally the was/now prices. Short (1-2 sentences), "
        "1-2 emojis, a few hashtags, safe for Instagram/WhatsApp. Vary the tone.\n"
        'Return JSON only: {"captions": [string, ...]} with exactly '
        f"{n} items.\n\n"
        f"Product name: {product_name}\nCategory: {category}\nDescription: {description}\n"
        f"Discount: {pct}% OFF (Rs {original_price} -> Rs {discounted_price})\n"
        f"Campaign type: {campaign_type}{extra}"
    )


def caption_prompt(product_name, description, category, campaign_type, additional_instructions, n):
    """Prompt for the real Gemini caption path — returns JSON {"captions": [...]}."""
    extra = (
        f"\nCreative direction from the retailer: {additional_instructions}"
        if additional_instructions
        else ""
    )
    return (
        "You are a social-media marketing copywriter for a Pakistani retail shop. "
        f"Write {n} distinct, ready-to-post promotional captions for the product below, "
        "suited to the campaign type. Each caption should be short (1-2 sentences), "
        "engaging, include 1-2 relevant emojis and a few hashtags, and be safe for "
        "Instagram/WhatsApp. Vary the tone across the options.\n"
        'Return JSON only: {"captions": [string, ...]} with exactly '
        f"{n} items.\n\n"
        f"Product name: {product_name}\nCategory: {category}\n"
        f"Description: {description}\nCampaign type: {campaign_type}{extra}"
    )


# ---------------------------------------------------------------------------
# Style selection (weighted-random rotation over the candidate library)
# ---------------------------------------------------------------------------


def select_styles(candidates: list[dict], category: str, event: str, n: int) -> list[dict]:
    """Pick `n` DISTINCT styles from the candidates, weighted toward exact
    category/event matches but stochastic so repeated requests genuinely rotate.
    Weighted sampling WITHOUT replacement."""
    pool = list(candidates or [])
    if not pool:
        return []
    cat = (category or "").strip().lower()
    ev = (event or "").strip().lower()

    def weight(s: dict) -> float:
        w = 1.0
        sc = str(s.get("category", "")).lower()
        se = str(s.get("event_season", "")).lower()
        if sc == cat and cat:
            w += 2.0
        elif sc == "general":
            w += 0.4
        if ev and ev != "general" and se == ev:
            w += 2.5
        elif se == "general":
            w += 0.3
        return w

    chosen: list[dict] = []
    used_layouts: set[str] = set()
    for _ in range(min(n, len(pool))):
        # Down-weight styles whose layout was already chosen so the options come
        # out STRUCTURALLY distinct (not three of the same layout), while still
        # honouring category/event relevance and staying stochastic.
        weights = [
            weight(s) * (0.12 if str(s.get("layout_key")) in used_layouts else 1.0)
            for s in pool
        ]
        idx = random.choices(range(len(pool)), weights=weights, k=1)[0]
        pick = pool.pop(idx)
        chosen.append(pick)
        used_layouts.add(str(pick.get("layout_key")))
    return chosen


_TONE = {
    "clothing": "bold, fashionable and aspirational",
    "beauty": "elegant, glossy and aspirational",
    "electronics": "clean, crisp and modern",
    "food": "warm, fresh and appetizing",
    "home": "cozy, tasteful and lifestyle-oriented",
    "general": "friendly, clear and value-focused",
}


def tone_for_category(category: str) -> str:
    return _TONE.get((category or "").strip().lower(), _TONE["general"])


_HEX_RE = re.compile(r"^#(?:[0-9a-fA-F]{6})$")


def _is_hex(value) -> bool:
    return bool(value) and bool(_HEX_RE.match(str(value).strip()))


def build_image_prompt(
    name, category, description, campaign, event, instructions, price, shop, contact, style: dict,
    brand_accent_color=None, has_logo=False,
) -> str:
    """Construct the style-driven Gemini image-generation prompt for one design
    option. References the selected style as INSPIRATION only (not to copy).

    Retailer branding (Module 7) is described as prompt CONTEXT so the real Gemini
    image path (IMAGE_GEN_MODE=gemini) honours it too — the accent colour as the
    primary highlight, and a reserved bottom-right corner for the overlaid logo."""
    colors = style.get("colors") or {}
    palette = ", ".join(str(v) for v in colors.values()) if colors else "the style's palette"
    ev = f" Occasion/season: {event}." if event and event.lower() != "general" else ""
    lines = [
        "Create an original, professional, eye-catching square (1:1) social-media "
        f"promotional advertisement for this product: '{name}'"
        + (f" ({category})" if category else "") + ".",
        f"Use the product exactly as shown in the provided reference photo and make it the clear hero — do not alter the product itself.",
        f"Campaign: {campaign}.{ev}",
        f"Overall tone: {tone_for_category(category)}.",
        f"Draw visual INSPIRATION (do not copy) from the '{style.get('name')}' style — "
        f"{style.get('style')}: {style.get('layout_notes', '')} "
        f"Typography direction: {style.get('typography_notes', '')} "
        f"Lean on this colour palette: {palette}.",
        "Include a bold headline, the product name, a prominent price/discount badge, "
        "the shop brand, and a clear call-to-action. Balanced, modern composition.",
    ]
    if price:
        lines.append(f"Feature the price: Rs {price}.")
    if shop:
        lines.append(f"Shop/brand name: {shop}.")
    if contact:
        lines.append(f"Contact to show: {contact}.")
    if _is_hex(brand_accent_color):
        lines.append(
            f"Use the retailer's brand accent colour {str(brand_accent_color).strip()} "
            "as the PRIMARY highlight/CTA colour (badges, price tag, call-to-action)."
        )
    if has_logo:
        lines.append(
            "Leave a small clear, uncluttered area in the BOTTOM-RIGHT corner for the "
            "retailer's logo, which is placed there afterwards — keep that corner clean."
        )
    if instructions:
        lines.append(f"IMPORTANT — follow the retailer's creative direction: {instructions}.")
    return " ".join(p for p in lines if p and p.strip())


def render_composite(
    style: dict, photo_bytes, name, category, campaign, price, highlight, shop, contact,
    brand_accent_color=None, logo_bytes=None,
) -> bytes:
    """Stub-path render: pick the layout by the style's layout_key and draw it with
    the style's palette (layouts.py). Retailer branding (Module 7) is applied
    additively: a valid brand accent colour overrides the palette's accent + CTA
    (the "brand pop"), keeping the style's structure/base colours so options stay
    diverse; the logo is overlaid in a consistent corner. Both absent → default
    StyleTemplate behaviour, unchanged. Deterministic PNG bytes."""
    colors = dict(style.get("colors") or {})
    if _is_hex(brand_accent_color):
        accent = str(brand_accent_color).strip()
        colors["accent"] = accent
        colors["cta"] = accent
    return layouts.render_layout(
        str(style.get("layout_key", "podium")),
        photo_bytes, name, category, campaign, price, highlight, shop, contact,
        colors, logo_bytes=logo_bytes,
    )
