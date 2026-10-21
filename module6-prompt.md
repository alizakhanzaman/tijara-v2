# Module 6 — Business Analytics — prompt

Build Module 6 end-to-end per the SRS (FR‑59 through FR‑62): retailer-scoped KPIs, sales trend data, and vendor performance display. Implement fully in this session — don't stop to ask me first; where there's a genuine tradeoff, make the sensible call, comment it, and list it in your summary. This is a read-only analytics module — it computes and serves aggregates over data Modules 1–5 already produce (`Order`, `OrderItem`, `Vendor.composite_score`); it does **not** add new tables, and it does **not** include the mobile UI or admin-dashboard charts themselves (backend endpoints only, unless you tell me otherwise — flag if you think the Flutter/dashboard side belongs in this pass).

**Context:** No `analytics` module exists yet under `backend/src/modules/`. Real data now exists to aggregate: `Order` (`order_status`, `total_amount`, `created_at`, `origin_channel`) + `OrderItem` (`product_id`, `quantity`, `unit_price`, `line_total`) from Module 5 Phase D, and `Vendor.composite_score` (+ the cost/quality/delivery breakdown) from Module 3's `scoring.service.ts`. Follow the existing layered pattern: `modules/analytics/analytics.routes.ts` → `.controller.ts` → `.service.ts` → `.validators.ts` (Zod), mounted in `app.ts`, behind `authenticate` + `requireRetailer`, scoped via `getRetailerId(req)`.

---

## Part 1 — KPI computation (FR‑59)

* Add an endpoint (e.g. `GET /analytics/kpis`) that computes: total sales revenue, number of orders, and any other obviously useful summary metric (e.g. average order value) — **from `CONFIRMED` orders only** (business rule, FR‑59). Support an optional date-range query param (e.g. `from`/`to`) so the same endpoint can back "this week" / "this month" / all-time views; default to all-time if omitted.
* Keep the aggregation in Prisma (`aggregate`/`groupBy`) rather than pulling all rows into Node and summing in memory.

## Part 2 — Sales trend data (FR‑60)

* Add an endpoint (e.g. `GET /analytics/sales-trend`) that returns a time-bucketed series of sales (revenue and/or order count per day/week — pick a sensible default granularity and let it be overridden by a query param) suitable for a frontend chart to consume directly. Confirmed orders only, same as Part 1.
* This is data-shaping only — the actual chart rendering is a frontend concern (mobile/dashboard), not this endpoint.

## Part 3 — Vendor performance display (FR‑61)

* Add an endpoint (e.g. `GET /analytics/vendor-performance`) that surfaces each active vendor's cost/quality/delivery breakdown and `composite_score` for the retailer — this is largely a read over what `scoring.service.ts` already computes and persists on `Vendor`; don't recompute scoring logic here, just expose it in a shape convenient for an analytics view (e.g. sorted by `composite_score` descending).

## Part 4 — Retailer isolation (FR‑62)

* Every analytics query filters by the authenticated retailer's `retailer_id` via `getRetailerId(req)` — no cross-tenant leakage, consistent with the ownership-guard pattern from Modules 3–4. There's nothing to "own" by id here (these are aggregates, not fetch-by-id resources), so isolation just means every query's `where` clause is retailer-scoped; double check none of the three endpoints can be tricked into aggregating another retailer's data via a query param.

## Part 5 — Tests

* KPI totals: seed confirmed + cancelled/pending orders for a retailer, assert only confirmed ones count toward revenue/order-count.
* Date-range filtering on KPIs and sales trend: orders outside the range are excluded.
* Sales trend bucketing: orders on the same day/week aggregate into one bucket with the right sum.
* Vendor performance: returned scores/breakdown match what `scoring.service.ts` last persisted; inactive vendors excluded (mirror the Module 3/4 soft-delete list convention).
* Retailer isolation: retailer A's KPIs/trend/vendor-performance never include retailer B's orders or vendors.
* Add a smoke-test script under `backend/scripts/test-module6.ts` (or `.sh`, matching the style of `test-module3.sh`/`test-module4.sh`) — no ai-service dependency, this module is pure DB aggregation, so it should run fully offline against the local backend + DB.

---

At the end, give me: what you built, the endpoints and their query params, any judgment calls (trend granularity, which KPIs beyond the three named ones, whether inactive vendors are excluded) with one-line tradeoffs, and how to run the test. **Out of scope:** frontend chart/dashboard rendering (unless you flag that it should be in-scope), and anything beyond FR‑59–62 (no forecasting, no marketing, no bundling — those are Modules 7–9).
