"""
Module 3 (FE-6) — AI-generated vendor-recommendation justification.

Same convention as Module 9's restocking interpretation and Module 8's promotion
rationale: Node computes the DECISION deterministically (which vendor wins, using
Module 3's composite_score + the vendor's offer for this product + stock urgency)
and this layer only turns those facts into a natural-language justification —
genuinely AI (Gemini) when a key is available, a faithful templated string under
AI_STUB_MODE. We never invent figures; every number in the text is one Node
supplied. No heavy imports here.
"""


def _fmt(n) -> str:
    """Format a number without a trailing .0 (Rs 250, not Rs 250.0)."""
    try:
        f = float(n)
    except (TypeError, ValueError):
        return str(n)
    return str(int(f)) if f == int(f) else str(round(f, 2))


def stub_vendor_justification(
    product_name: str,
    current_stock: int,
    low_stock_threshold: int,
    vendor: dict,
    candidate_count: int,
) -> str:
    """Deterministic, factual vendor-recommendation justification (AI_STUB_MODE)."""
    name = vendor.get("vendor_name", "This vendor")
    score = _fmt(vendor.get("composite_score", 0))
    price = vendor.get("unit_price")
    quality = vendor.get("quality_rating")
    delivery = vendor.get("delivery_days")

    lead = (
        f"{name} is the best-scored supplier for {product_name} "
        f"(composite score {score}/100"
        + (
            f" among {candidate_count} vendors that stock it"
            if candidate_count > 1
            else ", the only vendor that stocks it"
        )
        + ")."
    )

    offer_bits = []
    if price is not None:
        offer_bits.append(f"Rs {_fmt(price)} per unit")
    if quality is not None:
        offer_bits.append(f"a quality rating of {_fmt(quality)}/5")
    if delivery is not None:
        offer_bits.append(f"about {_fmt(delivery)}-day delivery")
    offer = (" It offers " + ", ".join(offer_bits) + ".") if offer_bits else ""

    if current_stock <= low_stock_threshold:
        urgency = (
            f" Stock is low ({current_stock} left vs a reorder threshold of "
            f"{low_stock_threshold}), so place a restock order with them soon."
        )
    else:
        urgency = (
            f" Current stock is {current_stock} (threshold {low_stock_threshold}); "
            f"reorder from them when it runs low."
        )

    return lead + offer + urgency


def vendor_prompt(
    product_name: str,
    category: str,
    current_stock: int,
    low_stock_threshold: int,
    vendor: dict,
    candidate_count: int,
    additional_instructions: str,
) -> str:
    offer_bits = []
    if vendor.get("unit_price") is not None:
        offer_bits.append(f"unit price Rs {_fmt(vendor['unit_price'])}")
    if vendor.get("quality_rating") is not None:
        offer_bits.append(f"quality rating {_fmt(vendor['quality_rating'])}/5")
    if vendor.get("delivery_days") is not None:
        offer_bits.append(f"delivery ~{_fmt(vendor['delivery_days'])} days")
    offer_str = ", ".join(offer_bits) or "no per-product offer details on record"

    return (
        "You are a procurement assistant for a Pakistani retail shop. Given the "
        "facts about the best-scored supplier for a product, write ONE concise, "
        "practical recommendation (2-3 sentences) explaining WHY to source this "
        "product from this vendor. Use ONLY the figures provided — never invent "
        "numbers. Mention the vendor's standing, its offer, and whether stock is "
        "low enough to reorder now.\n"
        'Return JSON only: {"justification": string}.\n\n'
        f"Product: {product_name}"
        + (f" (category: {category})" if category else "")
        + "\n"
        f"Recommended vendor: {vendor.get('vendor_name', 'unknown')}\n"
        f"Composite score: {_fmt(vendor.get('composite_score', 0))}/100 "
        f"(best of {candidate_count} vendor(s) that stock this product)\n"
        f"Vendor's offer for this product: {offer_str}\n"
        f"Current stock: {current_stock} (reorder threshold {low_stock_threshold})\n"
        f"Retailer instructions: {additional_instructions or 'none'}\n"
    )
