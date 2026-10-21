"""
Module 9 — Demand Forecasting (ai-service: ARIMA time-series modelling).

Real statistical modelling (statsmodels), so it lives here alongside the Apriori
mining and FAISS matching, not in Node. Node owns the DB and tenant scoping and
hands us a product's raw confirmed-sale records (each a {date, quantity}); we
turn those into a REGULAR time series and fit an ARIMA model to forecast demand
for the next period(s). This module never touches the database.

Why a REGULAR series first (the key judgment call)
--------------------------------------------------
Retail sales are irregular / event-driven: a product sells on some days and not
others, so the raw records are unevenly spaced in time. ARIMA assumes evenly-
spaced observations, so we RESAMPLE the records onto a fixed calendar grid before
fitting:

  * bucket the sale quantities into fixed periods (WEEKLY by default, daily
    optional), summing units within each bucket, and
  * ZERO-FILL empty buckets — a period with no sale is genuine zero demand, not a
    gap to interpolate. Zero-filling is what makes the series regular and lets
    ARIMA learn the true cadence of demand (the quiet weeks are signal too).

WEEKLY is the default because a single SME product often sells only a handful of
times a week; a daily series is then mostly zeros (near-degenerate for ARIMA and
it just forecasts ~0), whereas weekly buckets smooth intermittent demand into a
learnable trend and match how a shopkeeper reasons about restocking ("units per
week"). Granularity is overridable per request.

Minimum-data gate
-----------------
Per the SRS / CLAUDE.md domain rule we require >= MIN_RECORDS (10) raw sale
records before fitting; below that we return ``sufficient_data=false`` and fit
nothing — the same honest "insufficient data" contract as Module 8's Apriori
gate (which sits higher, at 15 orders, because co-purchase needs pair-level
evidence while a single-product series needs fewer points).

Robustness
----------
ARIMA can fail to converge on short / constant / all-zero series. We grid-search
a small set of (p,d,q) orders and keep the lowest-AIC fit; if none fit, we fall
back to a naive mean-of-recent-buckets forecast so the endpoint always returns
something usable and honestly labelled (model.method says which path ran).
"""

import warnings

import numpy as np
import pandas as pd

MIN_RECORDS = 10
DEFAULT_GRANULARITY = "weekly"
DEFAULT_HORIZON = 4

# granularity -> (pandas resample rule, days per bucket)
_FREQ = {"weekly": "W", "daily": "D"}
_BUCKET_DAYS = {"weekly": 7, "daily": 1}

# Small candidate order grid, kept deliberately low-order for short SME series.
# A differencing term (d=1) is included so a trending demand series is handled.
_ORDER_CANDIDATES = [
    (1, 1, 1), (1, 1, 0), (0, 1, 1), (1, 0, 0), (0, 1, 0),
    (2, 1, 1), (1, 0, 1), (2, 1, 0), (0, 1, 2), (2, 0, 0),
]


def _resample_rule(granularity: str) -> str:
    return _FREQ.get(granularity, "W")


def _to_series(sales, granularity: str) -> pd.Series:
    """Build a regular, zero-filled demand series from raw {date, quantity} rows.

    Same-day records are summed, then the whole thing is resampled to the chosen
    fixed frequency with empty buckets filled as 0.0 (see module docstring).
    """
    dates: list[pd.Timestamp] = []
    qtys: list[float] = []
    for s in sales:
        ts = pd.to_datetime(s.get("date"), errors="coerce")
        if pd.isna(ts):
            continue
        try:
            q = float(s.get("quantity", 0) or 0)
        except (TypeError, ValueError):
            q = 0.0
        dates.append(ts.normalize())
        qtys.append(q)

    if not dates:
        return pd.Series(dtype="float64")

    raw = pd.Series(qtys, index=pd.DatetimeIndex(dates))
    raw = raw.groupby(raw.index).sum()  # combine multiple sales on the same day
    rule = _resample_rule(granularity)
    # resample().sum() already yields 0 for empty buckets across the range; asfreq
    # guarantees the index is a complete, regular grid (no gaps) end-to-end.
    series = raw.resample(rule).sum().asfreq(rule, fill_value=0.0).fillna(0.0)
    return series.astype("float64")


def _fit_arima(series: pd.Series):
    """Grid-search the candidate orders; return (result, order, aic) or None."""
    from statsmodels.tsa.arima.model import ARIMA

    y = series.astype(float)
    best = None
    for order in _ORDER_CANDIDATES:
        # An order needs enough observations to estimate its parameters.
        if len(y) <= (order[0] + order[2] + order[1] + 1):
            continue
        try:
            with warnings.catch_warnings():
                warnings.simplefilter("ignore")  # convergence/freq warnings are noise here
                res = ARIMA(y, order=order).fit()
            aic = float(res.aic)
        except Exception:  # noqa: BLE001 — a non-fitting order is just skipped
            continue
        if not np.isfinite(aic):
            continue
        if best is None or aic < best[2]:
            best = (res, order, aic)
    return best


def forecast_demand(
    sales,
    *,
    granularity: str = DEFAULT_GRANULARITY,
    horizon: int = DEFAULT_HORIZON,
    min_records: int = MIN_RECORDS,
) -> dict:
    """Forecast the next ``horizon`` periods of demand from raw sale records.

    Returns a dict ready to serialise:
      sufficient:   {sufficient_data, data_points_used, series_length,
                     granularity, horizon, model:{type,order,aic,method},
                     forecast:[{period, predicted_demand}], history:[{period,units}],
                     total_forecast}
      insufficient: {sufficient_data:false, data_points_used, reason, forecast:[]}
    """
    granularity = granularity if granularity in _FREQ else DEFAULT_GRANULARITY
    horizon = max(1, int(horizon))

    # data_points_used = count of raw sale records that carry a usable date
    # (one per confirmed order line) — this is what the >=10 gate measures.
    n_records = int(
        sum(1 for s in sales if not pd.isna(pd.to_datetime(s.get("date"), errors="coerce")))
    )

    if n_records < min_records:
        return {
            "sufficient_data": False,
            "data_points_used": n_records,
            "granularity": granularity,
            "horizon": horizon,
            "reason": (
                f"Need at least {min_records} historical sales records to train a "
                f"demand model (have {n_records})."
            ),
            "forecast": [],
            "history": [],
        }

    series = _to_series(sales, granularity)
    series_length = int(len(series))
    bucket_days = _BUCKET_DAYS[granularity]

    # Fit ARIMA only when there's enough regular signal; otherwise fall back.
    fit = _fit_arima(series) if series_length >= 4 and series.sum() > 0 else None
    if fit is not None:
        res, order, aic = fit
        try:
            pred = np.asarray(res.forecast(steps=horizon), dtype=float)
        except Exception:  # noqa: BLE001 — degrade to the mean fallback below
            fit = None
    if fit is not None:
        # Demand can't be negative; clamp and round.
        forecast_values = [max(0.0, float(v)) for v in pred]
        model_info = {
            "type": "ARIMA",
            "order": list(order),
            "aic": round(aic, 3),
            "method": "arima_grid_aic",
        }
    else:
        # Naive fallback: mean of the last few buckets. Keeps the endpoint useful
        # when ARIMA can't fit (series too short / constant / all-zero).
        recent = series.tail(min(series_length, 8)) if series_length else series
        mean_val = float(recent.mean()) if len(recent) else 0.0
        forecast_values = [max(0.0, mean_val)] * horizon
        model_info = {
            "type": "MEAN_FALLBACK",
            "order": None,
            "aic": None,
            "method": "mean_last_buckets",
            "window": int(len(recent)),
        }

    last = series.index[-1] if series_length else pd.Timestamp.today().normalize()
    forecast = [
        {
            "period": (last + pd.Timedelta(days=bucket_days * i)).date().isoformat(),
            "predicted_demand": round(v, 2),
        }
        for i, v in enumerate(forecast_values, start=1)
    ]
    history = [
        {"period": idx.date().isoformat(), "units": round(float(val), 2)}
        for idx, val in series.items()
    ]

    return {
        "sufficient_data": True,
        "data_points_used": n_records,
        "series_length": series_length,
        "granularity": granularity,
        "horizon": horizon,
        "model": model_info,
        "forecast": forecast,
        "history": history,
        "total_forecast": round(sum(f["predicted_demand"] for f in forecast), 2),
    }


# ---------------------------------------------------------------------------
# Restocking-recommendation interpretation (Part 3). The NUMBERS
# (suggested_quantity / timing) are computed deterministically in Node; here we
# only turn the facts into natural language — genuinely AI (Gemini) when a key is
# available, a faithful templated string under AI_STUB_MODE. This mirrors the
# project's "compute the figures, let AI phrase them" convention (Module 8
# promotions, Phase D order replies).
# ---------------------------------------------------------------------------


def _period_word(granularity: str) -> str:
    return "week" if granularity == "weekly" else "day"


def stub_restock_justification(
    product_name: str,
    granularity: str,
    forecast,
    current_stock: int,
    suggested_quantity: int,
    suggested_timing: str,
    lead_time_days,
    vendor_name,
) -> str:
    """Deterministic, factual restocking justification (offline / AI_STUB_MODE)."""
    total = round(sum(float(f.get("predicted_demand", 0)) for f in forecast), 1)
    per = _period_word(granularity)
    horizon = len(forecast)
    facts = [
        f"Demand for {product_name} is forecast at about {total} unit(s) over the "
        f"next {horizon} {per}(s)",
        f"current stock is {current_stock} unit(s)",
    ]
    if vendor_name and lead_time_days is not None:
        facts.append(f"{vendor_name} delivers in ~{lead_time_days} day(s)")
    elif vendor_name:
        facts.append(f"preferred supplier is {vendor_name}")
    base = "; ".join(facts) + "."
    timing = (suggested_timing or "").strip().rstrip(".")
    if suggested_quantity > 0:
        action = f" Recommend ordering about {suggested_quantity} unit(s) — {timing.lower()}."
    else:
        action = f" No restock needed right now — {timing.lower()}."
    return base + action


def restock_prompt(
    product_name: str,
    category: str,
    granularity: str,
    forecast,
    current_stock: int,
    suggested_quantity: int,
    suggested_timing: str,
    lead_time_days,
    vendor_name,
    additional_instructions: str,
) -> str:
    total = round(sum(float(f.get("predicted_demand", 0)) for f in forecast), 1)
    per = _period_word(granularity)
    forecast_str = ", ".join(
        f"{f.get('period')}: {f.get('predicted_demand')}" for f in forecast
    )
    return (
        "You are an inventory assistant for a Pakistani retail shop. Given a demand "
        "forecast and the stock/supplier facts, write ONE concise, practical "
        "restocking recommendation (2-3 sentences) a shopkeeper can act on right "
        "away. Use ONLY the figures provided — never invent numbers. Mention the "
        "suggested quantity, the timing, and the vendor if one is given.\n"
        'Return JSON only: {"justification": string}.\n\n'
        f"Product: {product_name}"
        + (f" (category: {category})" if category else "")
        + "\n"
        f"Forecast per {per} (next {len(forecast)}): {forecast_str}\n"
        f"Total forecast demand: {total} unit(s)\n"
        f"Current stock: {current_stock} unit(s)\n"
        f"Preferred vendor: {vendor_name or 'none on record'}"
        + (
            f" (lead time ~{lead_time_days} days)"
            if lead_time_days is not None
            else " (lead time unknown)"
        )
        + "\n"
        f"Suggested order quantity: {suggested_quantity} unit(s)\n"
        f"Suggested timing: {suggested_timing}\n"
        f"Retailer instructions: {additional_instructions or 'none'}\n"
    )
