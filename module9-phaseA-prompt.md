# Module 9 — Demand Forecasting — Phase A prompt

Build Phase A of Module 9: time-series data preparation + ARIMA model training, end-to-end, per the SRS (FR‑78, FR‑79). Implement fully in this session — don't stop to ask me first. Where there's a genuine tradeoff, make the sensible call, comment it at the call site, and list it in your summary. This phase ends with "a retailer's per-product sales history trains a real ARIMA model and produces forecast numbers in the DB" — it does **not** include the AI Agent's natural-language interpretation or dashboard insights (that's Phase B, FR‑80/81).

**Context:** Modules 1–5 are complete; `Order`/`OrderItem` (Module 5 Phase D) now generate real sales history to forecast from. `ForecastModel` and `ForecastResult` exist in `schema.prisma` but are completely unused — no service, no route, no training code anywhere. Nothing in `ai-service/` does forecasting yet (it only has Gemini reply/keyword/intent endpoints + FAISS semantic matching from Module 5). Statsmodels/ARIMA is listed in the tech stack but not yet a dependency.

Relevant schema:
```
model ForecastModel {
  model_id, retailer_id, product_id (unique), model_parameters (Json),
  trained_at, data_points_used, is_stale (Boolean, default false), model_file_path
}
model ForecastResult {
  result_id, model_id, retailer_id, product_id, forecast_period (String),
  predicted_demand (Decimal), generated_at
}
```
Note `ForecastModel.product_id` is `@unique` — one model per product per retailer, consistent with FR‑82's per-retailer isolation.

---

## Part 1 — Time-series data preparation (FR‑78)

* Add a Node service that, given a `retailer_id` + `product_id`, groups that product's **confirmed** `OrderItem` history (via `Order.order_status = CONFIRMED`, joined through `OrderItem`) into a structured time series — decide and implement a sensible granularity (daily vs. weekly aggregation is a real call here; weekly is likely more robust against Pakistani SME sales sparsity, but justify whichever you pick).
* This is the shared data prep both manual and automatic training will call — put it somewhere reusable (e.g. `modules/forecast/timeseries.service.ts`).

## Part 2 — ARIMA training endpoint (ai-service) (FR‑79)

* Add `POST /train-forecast` (or similar) to the ai-service: accepts a retailer/product's time-series array, trains an ARIMA model via `statsmodels`, persists the fitted model to disk at a path mirroring `ForecastModel.model_file_path` (same pattern as the FAISS per-retailer index files from Module 5), and returns the model parameters + a short forecast horizon of predicted values.
* **Minimum data (business rule):** refuse to train below **10 historical data points** — return a clear "not enough data yet" response rather than a cryptic statsmodels error.
* Add `requirements.txt` deps (`statsmodels`, and whatever ARIMA order-selection helper you use — `pmdarima` is optional/heavier, plain `statsmodels.tsa.arima.model.ARIMA` with a fixed or simply-searched `(p,d,q)` is enough for this phase; don't over-engineer order selection).

## Part 3 — Training trigger + staleness (FR‑79)

* **Manual trigger:** a retailer-scoped Node endpoint (e.g. `POST /products/:id/train-forecast`) that calls the ai-service, persists/updates the `ForecastModel` row (`model_parameters`, `data_points_used`, `trained_at`, `model_file_path`), and writes the initial `ForecastResult` row(s) for the returned forecast horizon.
* **Automatic staleness (business rule):** retrain when **more than 7 days since `trained_at`** OR **≥20 new sales records since last training** — mirror the `is_stale` lazy-flag pattern already established for `Vendor`/`Product` scoring and the Phase C FAISS index (mark stale on the triggering event, rebuild lazily on next relevant read/write, not a scheduler). Decide where staleness gets checked (e.g. on `GET` of forecast data, or on order finalization crossing the 20-sale threshold) and justify it.
* Each training run must record `data_points_used` (FR‑79's "recording the number of sales records used").

## Part 4 — Retailer isolation (FR‑82)

* Every query/write in this phase filters by the authenticated retailer's `retailer_id` — no client-supplied tenant id, following the existing `getRetailerId(req)` / ownership-guard pattern from Modules 3–4. A model or forecast belonging to another retailer is a 404, not a 403.

## Part 5 — Tests

* Time-series prep: confirmed orders for a product aggregate into the expected series; unconfirmed/cancelled orders are excluded.
* Below-minimum data (< 10 points): training is refused with a clear message, no `ForecastModel` written.
* Successful training: `ForecastModel` + `ForecastResult` rows persisted with correct `data_points_used`; model file written to disk.
* Staleness: simulate >7 days elapsed and ≥20 new sales — confirm the retrain trigger fires; confirm it does *not* fire below both thresholds.
* Retailer isolation: retailer A cannot train/read/trigger retailer B's forecast model.
* Follow the Module 5 test convention — a script under `backend/scripts/test-module9-phaseA.ts`, offline-runnable where possible (ai-service call is local/deterministic, no Gemini dependency in this phase).

---

At the end, give me: what you built, any new dependencies/migrations, the judgment calls you made (granularity, order-selection approach, staleness-check trigger point) with one-line tradeoffs each, and how to run the test. **Out of scope for Phase A:** AI Agent forecast interpretation, natural-language restocking recommendations, and dashboard insights (FR‑80/81 — that's Phase B).
