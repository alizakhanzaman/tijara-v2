# Module 8 — Bundling & Promotion Optimizer — Mobile UI prompt

Build the Flutter mobile UI for Module 8, end-to-end. Implement fully in this session — don't stop to ask me first; where there's a genuine UI/UX call, make the sensible one, comment it, and list it in your summary. The backend + ai-service for Module 8 are complete and verified (`test-module8.ts` green, demo seed script exists) — this prompt is purely the retailer-facing screens, following the exact pattern Module 7's Marketing Hub established (the most recent mobile addition).

**Context:** `mobile/lib/` has no bundle/promotion screens or service yet. Look at `lib/screens/marketing_hub_screen.dart`, `marketing_content_screen.dart`, `marketing_history_screen.dart`, and `lib/services/marketing_service.dart` as your direct precedent for structure, loading-state handling, and how a "generate" action with a result view is done. Also look at `vendors_list_screen.dart` + `vendor_detail_screen.dart` for the simpler list/detail/CRUD pattern, since manual bundles are closer to that. Routing goes in `lib/router.dart` (`go_router`, follow the existing route-declaration order — literal paths before `:id` groups, same as `/orders/draft/:id` before `/orders/:id`). New service goes in `lib/services/`, registered as a `late final` singleton in `lib/locator.dart` per the existing no-DI-framework convention. Networking goes through the existing `dio` instance with its JWT interceptor; map errors via the existing `ApiException` pattern.

**Backend endpoints available (all behind JWT, retailer-scoped):**

Manual bundles:
- `GET /bundles` — list active bundles (source MANUAL or AI_GENERATED-and-approved, since approval flips `is_active=true`)
- `POST /bundles` — `{bundle_name, bundle_price, items: [{product_id, quantity}]}`
- `GET /bundles/:id`, `PATCH /bundles/:id` (`bundle_name?`, `bundle_price?`, `is_active?`), `DELETE /bundles/:id` (soft delete)
- `POST /bundles/:id/reactivate`
- `GET /bundles/:id/items`, `POST /bundles/:id/items` (`{product_id, quantity}`), `DELETE /bundles/:id/items/:itemId`

AI-suggested bundles:
- `POST /bundles/generate-suggestions` — optional body to override Apriori params (`lookback_days`, `min_orders`, `min_support`, `min_confidence`, `min_lift`, `max_suggestions`); empty body uses tuned defaults. Response includes `sufficient_data: boolean` — false means not enough order history yet, with no suggestions persisted.
- `GET /bundles/suggestions` — pending (`is_active=false`, `source=AI_GENERATED`) bundles, each carrying `ai_metadata` (`{support, confidence, lift, ...}`) for the "why" explanation
- `POST /bundles/:id/approve` — activates it (now shows in `GET /bundles`)
- `POST /bundles/:id/reject` — hard-deletes the suggestion

Promotions:
- `POST /promotions/generate` — computes `ProductPerformance` + emits `PromotionSuggestion`s (regenerating replaces only un-acted suggestions)
- `GET /promotions/suggestions?is_acted_upon=` — each has `product_id`, `suggestion_type` (`DISCOUNT | BUNDLE | CLEARANCE`), `suggested_discount` (whole-number percent), `rationale` (templated, human-readable text — just render it, don't reformat it)
- `PATCH /promotions/suggestions/:id` — `{is_acted_upon: true}`

Data shapes: `Bundle {bundle_id, bundle_name, bundle_price, is_active, source, ai_metadata, bundle_items: [{product_id, quantity, product: {name, ...}}]}`. `PromotionSuggestion {suggestion_id, product_id, suggestion_type, suggested_discount, rationale, is_acted_upon, generated_at, product}`.

---

## Part 1 — Bundles service + list/detail (manual CRUD)

* `lib/services/bundle_service.dart` wrapping the endpoints above.
* **Bundles list screen** — shows active bundles (name, price, item count/names, a badge distinguishing `MANUAL` vs `AI_GENERATED` source), pull-to-refresh, tap-through to detail. Empty state when there are none yet.
* **Bundle detail/create/edit screen** — form for `bundle_name` + `bundle_price`, a product picker (reuse whatever product-selection pattern Module 7's product picker in Marketing Hub uses) to add items with quantity, remove-item action (disable/hide when it's the last item — the backend 400s on that, so avoid letting the user hit it blind), deactivate/reactivate action mirroring the vendor/product detail screens' pattern.

## Part 2 — AI suggestions review flow

* **Suggestions screen** (or a tab/section on the bundles list) — a "Generate suggestions" action that calls `POST /bundles/generate-suggestions` with a loading state, then lists `GET /bundles/suggestions` results. Each suggestion card shows the bundle name/price/items **and** the `ai_metadata` explanation in plain terms (e.g. "Bought together in X% of orders, Yx more often than chance" from support/lift — translate the numbers into a sentence, don't just dump raw JSON).
* Handle `sufficient_data: false` from the generate call with a clear "not enough order history yet" empty state, not a silent no-op.
* **Approve** and **Reject** actions per suggestion card, with a confirm-before-reject (reject is a hard delete, per the backend). On approve, the suggestion should disappear from this list and be reachable from the main bundles list.

## Part 3 — Promotion suggestions

* `lib/services/promotion_service.dart` wrapping the promotion endpoints.
* **Promotions screen** — a "Generate" action (`POST /promotions/generate`), then a list of `GET /promotions/suggestions` cards: product name, suggestion type badge (`DISCOUNT`/`CLEARANCE`/`BUNDLE`), suggested discount %, and the rationale text rendered as-is. Filter/toggle for acted-upon vs. pending (`is_acted_upon` query param).
* **Mark as acted-upon** action per card (`PATCH .../suggestions/:id`) — once marked, move it out of the default pending view (respect the query filter rather than re-fetching everything).

## Part 4 — Navigation entry points

* Add a dashboard tile (or a section under an existing "Growth"/"Marketing" area if one exists — check `dashboard_screen.dart` for how the Module 7 "AI Marketing" tile was added and mirror it) linking to Bundles and Promotions. Two tiles, or one "Bundles & Promotions" entry point with tabs — your call, but keep it discoverable in as few taps as the Marketing Hub is.
* Register all new routes in `router.dart` (e.g. `/bundles`, `/bundles/new`, `/bundles/:id`, `/bundles/suggestions`, `/promotions`).

## Part 5 — Verification

* `flutter analyze` clean.
* Manually verify against the real backend using the existing demo seed (`backend/scripts/seed-module8-bundles-demo.ts`, login `demo-m8@tijara.test` / `Demo1234`) — it already seeds planted co-purchase patterns and a dead-stock + slow-mover product, so suggestions should be non-empty out of the box. Confirm: bundles list renders, generate-suggestions surfaces the planted combos with sane explanations, approve/reject both work and update the lists correctly, promotions generate + display + mark-acted-upon works.
* If a physical-device or emulator check isn't feasible in this session, at minimum confirm the screens build and the service calls match the verified backend contract (cross-check against `test-module8.ts`'s assertions for the exact response shapes).

---

At the end, give me: the screens/files you added, the navigation entry points, any UX judgment calls (single vs. combined bundles/promotions entry point, how AI-metadata gets translated into plain language, empty-state handling) with one-line reasoning, and confirmation of the `flutter analyze` + demo-seed walkthrough results. **Out of scope:** any backend/ai-service changes (Module 8 backend is done and tested — this is UI-only), and Module 9 (forecasting, still fully unbuilt).
