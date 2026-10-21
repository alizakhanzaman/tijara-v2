"""
Module 8 — ai-service Apriori mining unit test (pure ML, no Gemini, no Node).

Runs bundling.suggest_bundles directly against synthetic baskets and asserts the
algorithm's behaviour and its minimum-data gates. Standalone (no pytest needed):

    cd ai-service
    ./.venv/Scripts/python.exe test_bundles.py      # Windows venv
    # or: python test_bundles.py
"""

import bundling

failures = 0


def check(name, cond, detail=""):
    global failures
    status = "PASS" if cond else "FAIL"
    line = f"  {status}: {name}"
    if not cond and detail:
        line += f" -> {detail}"
    print(line)
    if not cond:
        failures += 1


def has_bundle(bundles, *product_ids):
    """True if a returned bundle's product set equals the given ids."""
    want = set(product_ids)
    return any(set(b["product_ids"]) == want for b in bundles)


def get_bundle(bundles, *product_ids):
    want = set(product_ids)
    for b in bundles:
        if set(b["product_ids"]) == want:
            return b
    return None


# ---------------------------------------------------------------------------
# [A] Clear co-purchase pattern surfaces with correct metrics
# ---------------------------------------------------------------------------
print("\n[A] Apriori surfaces the expected co-purchase pattern")
tx = []
for _ in range(9):
    tx.append(["rice", "sugar"])          # strong pair (12 total incl. below)
for _ in range(3):
    tx.append(["rice", "sugar", "tea"])   # + a 3-itemset
for _ in range(4):
    tx.append(["oil", "tea"])             # a second, higher-lift pair
tx += [["rice"], ["oil"], ["sugar"], ["flour"]]  # single-item noise
res = bundling.suggest_bundles(tx)

check("sufficient_data is True (20 orders)", res["sufficient_data"], str(res))
check("transaction_count = 20", res["transaction_count"] == 20, str(res["transaction_count"]))
check("rice+sugar bundle found", has_bundle(res["bundles"], "rice", "sugar"))
check("oil+tea bundle found", has_bundle(res["bundles"], "oil", "tea"))
check("3-itemset rice+sugar+tea found", has_bundle(res["bundles"], "rice", "sugar", "tea"))

rs = get_bundle(res["bundles"], "rice", "sugar")
check("rice+sugar support ~0.60", rs and abs(rs["support"] - 0.60) < 0.05, str(rs))
check("rice+sugar order_count = 12", rs and rs["order_count"] == 12, str(rs))
check("rice+sugar confidence > 0.8", rs and rs["confidence"] > 0.8, str(rs))
check("all bundles have lift >= 1.0", all(b["lift"] >= 1.0 for b in res["bundles"]))
# Ranked by lift desc — oil+tea (lift ~2.3) should outrank rice+sugar (~1.4).
ot = get_bundle(res["bundles"], "oil", "tea")
check("oil+tea has higher lift than rice+sugar", ot and rs and ot["lift"] > rs["lift"], f"{ot} vs {rs}")
check("bundles sorted by lift desc", res["bundles"] == sorted(res["bundles"], key=lambda b: (b["lift"], b["support"]), reverse=True))

# ---------------------------------------------------------------------------
# [B] Minimum-data threshold: too few orders -> insufficient
# ---------------------------------------------------------------------------
print("\n[B] Below the minimum order count -> insufficient data (no noise)")
few = [["rice", "sugar"]] * 8
r_few = bundling.suggest_bundles(few)
check("8 orders -> sufficient_data False", r_few["sufficient_data"] is False)
check("insufficient result has no bundles", r_few["bundles"] == [])
check("insufficient result explains why", "15 orders" in r_few["reason"], r_few["reason"])
# Exactly at the boundary (15) with enough multi-item baskets -> sufficient.
at_min = [["rice", "sugar"]] * 15
r_min = bundling.suggest_bundles(at_min)
check("exactly 15 orders -> sufficient", r_min["sufficient_data"] is True)
check("15x rice+sugar -> that bundle found", has_bundle(r_min["bundles"], "rice", "sugar"))

# ---------------------------------------------------------------------------
# [C] Enough orders but no multi-item baskets -> insufficient
# ---------------------------------------------------------------------------
print("\n[C] Plenty of orders but all single-item -> insufficient (no co-purchase signal)")
singles = [["rice"]] * 20
r_single = bundling.suggest_bundles(singles)
check("20 single-item orders -> sufficient_data False", r_single["sufficient_data"] is False)
check("reason mentions multi-item requirement", "2+" in r_single["reason"], r_single["reason"])

# ---------------------------------------------------------------------------
# [D] Absolute co-occurrence floor: 1-2 coincidences don't become a pattern
# ---------------------------------------------------------------------------
print("\n[D] A coincidental pair (appears twice) is NOT surfaced")
noise = []
for _ in range(8):
    noise.append(["rice", "sugar"])   # a genuine, frequent pair (8 >= floor)
noise.append(["chips", "candy"])      # a pair appearing only twice
noise.append(["chips", "candy"])
noise += [["milk"]] * 10              # single-item filler -> 20 orders total
r_noise = bundling.suggest_bundles(noise)
# 20 orders, 10 multi-item baskets (clears both gates), but chips+candy co-occur
# only twice < MIN_ABS_COUNT(3), so the effective support floor filters it out
# while the genuine rice+sugar pair (8 orders) survives.
check("20 orders -> data considered sufficient", r_noise["sufficient_data"] is True, str(r_noise))
check("genuine rice+sugar pair IS surfaced", has_bundle(r_noise["bundles"], "rice", "sugar"), str(r_noise["bundles"]))
check("coincidental chips+candy pair NOT surfaced", not has_bundle(r_noise["bundles"], "chips", "candy"), str(r_noise["bundles"]))

# ---------------------------------------------------------------------------
# [E] Per-basket product de-duplication (set semantics)
# ---------------------------------------------------------------------------
print("\n[E] Duplicate product within one basket counts once")
dup = [["rice", "rice", "sugar"]] * 16
r_dup = bundling.suggest_bundles(dup)
rs_dup = get_bundle(r_dup["bundles"], "rice", "sugar")
check("rice+sugar size is 2 (rice de-duped)", rs_dup and rs_dup["size"] == 2, str(rs_dup))
check("support = 1.0 (every basket has the pair)", rs_dup and abs(rs_dup["support"] - 1.0) < 0.001, str(rs_dup))

print(f"\n{'ALL PASSED' if failures == 0 else str(failures) + ' CHECK(S) FAILED'}")
import sys
sys.exit(1 if failures else 0)
