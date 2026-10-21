"""
Module 8 — Bundling & Promotion Optimizer (ai-service: association-rule mining).

Real ML, not deterministic rules, so it lives here (like the ARIMA forecasting
and FAISS matching) rather than in Node. Given a retailer's order history — one
"transaction" (basket) per order, each a set of product ids — we run the classic
**Apriori** algorithm (mlxtend, per the SRS/scope doc) to find frequently
co-purchased product combinations and score them by support / confidence / lift.

Node owns the database and tenant scoping; it hands us only anonymised baskets
(lists of product ids) and gets back candidate bundles it then persists. This
module never touches the DB and knows nothing about retailers beyond an id it
echoes back for logging.

Minimum-data threshold (the key judgment call)
----------------------------------------------
Apriori on too few baskets surfaces coincidences, not patterns. Two gates:

  * MIN_ORDERS (default 15) — total orders. Below this we return
    ``sufficient_data=false`` and mine nothing. This is higher than Module 9's
    forecasting floor (≥10 single-series points) on purpose: co-purchase needs
    *pair-level* evidence, so it takes more baskets to be trustworthy.
  * MIN_MULTI_ITEM_ORDERS (default 5) — orders containing ≥2 distinct products.
    Single-item baskets carry no co-purchase signal at all, so a shop with many
    orders but almost all single-item ones still can't be mined.

On top of the fractional ``min_support`` we also enforce an ABSOLUTE floor of
MIN_ABS_COUNT (3) co-occurrences, so a pair that happened to appear together in
one or two orders can never become a "pattern" in a small dataset:
``effective_support = max(min_support, MIN_ABS_COUNT / n_orders)``.
"""

import numpy as np
import pandas as pd
from mlxtend.frequent_patterns import apriori, association_rules
from mlxtend.preprocessing import TransactionEncoder

# Defaults (all overridable per request). Tuned for small SME retail datasets.
MIN_ORDERS = 15            # fewer orders than this -> insufficient data
MIN_MULTI_ITEM_ORDERS = 5  # need at least this many baskets with >=2 products
MIN_ABS_COUNT = 3          # an itemset must co-occur in >=3 orders regardless of %
DEFAULT_MIN_SUPPORT = 0.10
DEFAULT_MIN_CONFIDENCE = 0.30
DEFAULT_MIN_LIFT = 1.0     # lift > 1 => bought together MORE than by chance
DEFAULT_MAX_SUGGESTIONS = 5
DEFAULT_MAX_BUNDLE_SIZE = 3  # keep bundles practical (2- and 3-product combos)


def _normalise_transactions(transactions):
    """Drop empties and dedupe products within a basket (co-purchase is set-based:
    buying 2 bags of rice in one order is still one 'rice' in the basket)."""
    baskets = []
    for tx in transactions:
        items = sorted({str(p) for p in (tx or []) if str(p).strip()})
        if items:
            baskets.append(items)
    return baskets


def suggest_bundles(
    transactions,
    *,
    min_orders=MIN_ORDERS,
    min_multi_item_orders=MIN_MULTI_ITEM_ORDERS,
    min_support=DEFAULT_MIN_SUPPORT,
    min_confidence=DEFAULT_MIN_CONFIDENCE,
    min_lift=DEFAULT_MIN_LIFT,
    max_suggestions=DEFAULT_MAX_SUGGESTIONS,
    max_bundle_size=DEFAULT_MAX_BUNDLE_SIZE,
):
    """Mine co-purchase bundles from baskets. Returns a dict ready to serialise.

    Shape (sufficient):  {sufficient_data, transaction_count,
      multi_item_transaction_count, params, bundles:[{product_ids, size,
      support, confidence, lift, order_count}]}
    Shape (insufficient): {sufficient_data:false, ..., reason, bundles:[]}
    """
    baskets = _normalise_transactions(transactions)
    n = len(baskets)
    multi = sum(1 for b in baskets if len(b) >= 2)

    params = {
        "min_orders": min_orders,
        "min_multi_item_orders": min_multi_item_orders,
        "min_support": min_support,
        "min_confidence": min_confidence,
        "min_lift": min_lift,
        "max_bundle_size": max_bundle_size,
    }

    # --- Minimum-data gates -------------------------------------------------
    if n < min_orders:
        return {
            "sufficient_data": False,
            "transaction_count": n,
            "multi_item_transaction_count": multi,
            "params": params,
            "reason": (
                f"Need at least {min_orders} orders with purchase history to detect "
                f"co-purchase patterns (have {n})."
            ),
            "bundles": [],
        }
    if multi < min_multi_item_orders:
        return {
            "sufficient_data": False,
            "transaction_count": n,
            "multi_item_transaction_count": multi,
            "params": params,
            "reason": (
                f"Need at least {min_multi_item_orders} orders containing 2+ products "
                f"to find combinations (have {multi}). Most orders are single-item."
            ),
            "bundles": [],
        }

    # Absolute co-occurrence floor folded into the support threshold. Clamp to
    # (0, 1]: for a tiny basket count (only reachable via a low min_orders
    # override) MIN_ABS_COUNT/n could exceed 1 and Apriori rejects support > 1.
    effective_support = min(max(min_support, MIN_ABS_COUNT / n), 1.0)
    params["effective_min_support"] = round(effective_support, 4)

    # --- Apriori frequent-itemset mining -----------------------------------
    te = TransactionEncoder()
    encoded = te.fit(baskets).transform(baskets)
    df = pd.DataFrame(encoded, columns=te.columns_)

    freq = apriori(
        df, min_support=effective_support, use_colnames=True, max_len=max_bundle_size
    )
    # Bundle candidates are itemsets of 2+ products (a single product isn't a bundle).
    multi_itemsets = freq[freq["itemsets"].apply(lambda s: len(s) >= 2)]
    if multi_itemsets.empty:
        return {
            "sufficient_data": True,
            "transaction_count": n,
            "multi_item_transaction_count": multi,
            "params": params,
            "bundles": [],
        }

    # Support per itemset (as a frozenset key) straight from the frequent table.
    support_by_set = {frozenset(r.itemsets): float(r.support) for r in freq.itertuples()}

    # Association rules give us confidence + lift. Group each rule by the full
    # itemset it covers (antecedents ∪ consequents) and keep the strongest
    # (max-lift) rule per itemset — that's the bundle's headline metric.
    # mlxtend computes several metrics we don't use (conviction/certainty), which
    # divide-by-zero on some itemsets and emit harmless RuntimeWarnings — silence
    # them since we only read support/confidence/lift.
    with np.errstate(divide="ignore", invalid="ignore"):
        rules = association_rules(freq, metric="confidence", min_threshold=min_confidence)
    best = {}  # frozenset(itemset) -> {"confidence", "lift"}
    for r in rules.itertuples():
        itemset = frozenset(r.antecedents) | frozenset(r.consequents)
        if len(itemset) < 2:
            continue
        cur = best.get(itemset)
        if cur is None or r.lift > cur["lift"]:
            best[itemset] = {"confidence": float(r.confidence), "lift": float(r.lift)}

    bundles = []
    for itemset in multi_itemsets["itemsets"]:
        key = frozenset(itemset)
        metrics = best.get(key)
        if metrics is None:
            continue  # no rule cleared min_confidence -> too weak an association
        if metrics["lift"] < min_lift:
            continue  # not bought together more than chance
        support = support_by_set.get(key, 0.0)
        bundles.append(
            {
                "product_ids": sorted(key),
                "size": len(key),
                "support": round(support, 4),
                "confidence": round(metrics["confidence"], 4),
                "lift": round(metrics["lift"], 4),
                "order_count": round(support * n),
            }
        )

    # Strongest associations first (lift), break ties by how common they are.
    bundles.sort(key=lambda b: (b["lift"], b["support"]), reverse=True)

    return {
        "sufficient_data": True,
        "transaction_count": n,
        "multi_item_transaction_count": multi,
        "params": params,
        "bundles": bundles[:max_suggestions],
    }
