"""
Module 9 — ai-service ARIMA forecasting unit test (pure stats, no Gemini, no Node).

Runs forecasting.forecast_demand directly against synthetic sale histories and
asserts the time-series behaviour and the minimum-data gate. Standalone (no
pytest needed):

    cd ai-service
    ./.venv/Scripts/python.exe test_forecasting.py      # Windows venv
    # or: python test_forecasting.py
"""

from datetime import date, timedelta

import forecasting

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


def sales_from_weekly(weekly_units, start_days_ago=None):
    """Build raw daily sale records from a list of per-week unit counts.

    Each week's units are placed on the same weekday, one record per week, so the
    raw record count equals len(weekly_units) — handy for exercising the >=10 gate.
    """
    n = len(weekly_units)
    start = date.today() - timedelta(days=(start_days_ago or n * 7))
    records = []
    for i, units in enumerate(weekly_units):
        d = start + timedelta(days=i * 7)
        records.append({"date": d.isoformat(), "quantity": float(units)})
    return records


# ---------------------------------------------------------------------------
# [A] A clean upward-trending weekly series fits and forecasts forward
# ---------------------------------------------------------------------------
print("\n[A] Trending weekly demand -> ARIMA fits and forecasts")
trend = list(range(5, 25))  # 20 weeks, 5,6,...,24 units — clear upward trend
res = forecasting.forecast_demand(sales_from_weekly(trend), granularity="weekly", horizon=4)

check("sufficient_data True (20 records)", res["sufficient_data"], str(res)[:200])
check("data_points_used = 20", res["data_points_used"] == 20, str(res.get("data_points_used")))
check("granularity weekly", res["granularity"] == "weekly")
check("forecast has 4 periods", len(res["forecast"]) == 4, str(len(res["forecast"])))
check("all predictions non-negative", all(f["predicted_demand"] >= 0 for f in res["forecast"]))
check("model type is ARIMA (not fallback)", res["model"]["type"] == "ARIMA", str(res["model"]))
check("model records a (p,d,q) order", isinstance(res["model"].get("order"), list) and len(res["model"]["order"]) == 3, str(res["model"]))
# The series climbs to ~24; a sane forecast should land in a plausible band, not 0
# and not wildly off. Loose bounds keep this deterministic across statsmodels versions.
first = res["forecast"][0]["predicted_demand"]
check("first forecast is plausible (10..40)", 10 <= first <= 40, str(first))
check("history returned as regular buckets", len(res["history"]) >= 18, str(len(res["history"])))

# ---------------------------------------------------------------------------
# [B] Minimum-data gate: fewer than 10 records -> insufficient, nothing fit
# ---------------------------------------------------------------------------
print("\n[B] Below 10 sale records -> insufficient data (no model)")
few = forecasting.forecast_demand(sales_from_weekly([3, 4, 5, 6, 7, 8, 9]), horizon=4)  # 7 records
check("7 records -> sufficient_data False", few["sufficient_data"] is False)
check("insufficient has empty forecast", few["forecast"] == [])
check("insufficient reports data_points_used", few["data_points_used"] == 7, str(few.get("data_points_used")))
check("insufficient explains the >=10 rule", "10" in few["reason"], few.get("reason"))
# Exactly at the boundary (10) -> sufficient.
at_min = forecasting.forecast_demand(sales_from_weekly(list(range(10))), horizon=3)
check("exactly 10 records -> sufficient", at_min["sufficient_data"] is True, str(at_min)[:160])

# ---------------------------------------------------------------------------
# [C] Irregular / gappy history is zero-filled into a regular grid
# ---------------------------------------------------------------------------
print("\n[C] Irregular spacing -> resampled + zero-filled to a regular series")
# 12 sale records scattered irregularly across ~16 weeks (some weeks have none).
start = date.today() - timedelta(days=140)
offsets = [0, 2, 3, 14, 15, 30, 31, 45, 60, 61, 90, 110]  # uneven day gaps
irregular = [{"date": (start + timedelta(days=o)).isoformat(), "quantity": 2.0} for o in offsets]
res_irr = forecasting.forecast_demand(irregular, granularity="weekly", horizon=4)
check("irregular history is sufficient (12 records)", res_irr["sufficient_data"], str(res_irr)[:160])
check("series_length spans the gaps (>= 15 weekly buckets)", res_irr["series_length"] >= 15, str(res_irr.get("series_length")))
# Zero-fill means there must be at least one 0-unit bucket among the quiet weeks.
check("quiet weeks zero-filled (a 0 bucket exists)", any(h["units"] == 0 for h in res_irr["history"]), str(res_irr["history"][:5]))
check("forecast still 4 periods", len(res_irr["forecast"]) == 4)

# ---------------------------------------------------------------------------
# [D] Degenerate series (all identical / all zero) -> graceful fallback
# ---------------------------------------------------------------------------
print("\n[D] Constant + all-zero series -> graceful mean fallback, no crash")
constant = forecasting.forecast_demand(sales_from_weekly([5] * 14), horizon=3)
check("constant series returns a forecast", constant["sufficient_data"] and len(constant["forecast"]) == 3)
check("constant forecast ~= 5", abs(constant["forecast"][0]["predicted_demand"] - 5) <= 1.5, str(constant["forecast"][0]))
allzero = forecasting.forecast_demand(sales_from_weekly([0] * 14), horizon=3)
check("all-zero series -> forecast of 0", allzero["sufficient_data"] and all(f["predicted_demand"] == 0 for f in allzero["forecast"]), str(allzero["forecast"]))
check("all-zero uses the mean fallback (no ARIMA on flat zero)", allzero["model"]["type"] == "MEAN_FALLBACK", str(allzero["model"]))

# ---------------------------------------------------------------------------
# [E] Daily granularity honoured
# ---------------------------------------------------------------------------
print("\n[E] Daily granularity path")
start_d = date.today() - timedelta(days=40)
daily = [{"date": (start_d + timedelta(days=i)).isoformat(), "quantity": float(3 + (i % 4))} for i in range(40)]
res_d = forecasting.forecast_demand(daily, granularity="daily", horizon=7)
check("daily granularity reported", res_d["granularity"] == "daily")
check("daily forecast has 7 periods", len(res_d["forecast"]) == 7, str(len(res_d["forecast"])))
check("daily buckets are 1 day apart", (date.fromisoformat(res_d["forecast"][1]["period"]) - date.fromisoformat(res_d["forecast"][0]["period"])).days == 1)

# ---------------------------------------------------------------------------
# [F] Restocking interpretation stub is faithful to the inputs
# ---------------------------------------------------------------------------
print("\n[F] Stub restock justification references the real figures")
fc = [{"period": "2026-08-10", "predicted_demand": 12.0}, {"period": "2026-08-17", "predicted_demand": 13.0}]
j = forecasting.stub_restock_justification(
    "Basmati Rice 5kg", "weekly", fc, current_stock=8,
    suggested_quantity=30, suggested_timing="Order now", lead_time_days=3, vendor_name="Metro Wholesale",
)
check("justification names the product", "Basmati Rice 5kg" in j, j)
check("justification cites current stock", "8 unit" in j, j)
check("justification cites the suggested quantity", "30 unit" in j, j)
check("justification names the vendor + lead time", "Metro Wholesale" in j and "3 day" in j, j)
# Zero-order case reads as "no restock needed".
j0 = forecasting.stub_restock_justification(
    "Slow Item", "weekly", fc, current_stock=500, suggested_quantity=0,
    suggested_timing="No restock needed", lead_time_days=5, vendor_name="V",
)
check("zero-quantity justification says no restock", "No restock needed" in j0, j0)

print(f"\n{'ALL PASSED' if failures == 0 else str(failures) + ' CHECK(S) FAILED'}")
import sys

sys.exit(1 if failures else 0)
