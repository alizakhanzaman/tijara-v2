# Module 5 — Phase D prompt

Build Phase D of Module 5 end-to-end: close the loop from "the agent understands what the customer wants" (Phase C) to "a real order gets created, inventory is deducted, and the customer is confirmed." Implement all of it in this session — don't stop to ask me before building. Where a design decision has a tradeoff, make the sensible call, implement it, add a short code comment explaining the choice, and list those decisions in your final summary so I can review them after. Per the SRS this covers FR‑44, FR‑45, FR‑46, FR‑47, FR‑48, FR‑49, FR‑50, FR‑51, FR‑52, and FR‑57. This phase ends with "a confirmed order exists in the DB, stock went down via the ledger, and the customer got a confirmation message." It does **not** include analytics/reporting over those orders (Module 6).

**Context:** Phase C stops at a deterministic confirmation reply composed from live price/stock and writes the structured `{items:[{mention, matched_product_id, qty, unit_price, in_stock, ...}]}` to `AgentSession.session_context`. Nothing is persisted as an order yet — `DraftOrder`, `Order`, `OrderItem` are schema-only/unused. `agent.service.ts` currently does: KB miss → `extractOrderIntent` → if ORDER, match + compose a read-only confirmation reply → else `/generate-reply`. `sendReplyToCustomer` still only logs (Phase B stub). Relevant enums already exist: `DraftStatus {PENDING, CONFIRMED, EXPIRED, CANCELLED}`, `OrderStatus {PENDING, CONFIRMED, PROCESSING, COMPLETED, CANCELLED}`, `StockChangeType {SALE, ...}`, `ReferenceType {ORDER, ...}`, `AgentSessionStatus {ACTIVE, COMPLETED, EXPIRED, ABANDONED}`. Follow the established patterns in CLAUDE.md (tenant scoping, atomic ledgered stock changes from Module 4, idempotent `is_processed`, migrations via `migrate diff` + `migrate deploy` in non-interactive shells).

---

## Part 1 — Draft order generation & dispatch (FR‑45, FR‑44)

* When intent is ORDER and Phase C matched at least one in-stock product, build a **structured `DraftOrder`** from `AgentSession.session_context.items[]` instead of just replying: persist `DraftOrder` with `draft_status = PENDING`, `draft_content` (JSON snapshot of line items — `product_id`, name, `quantity`, `unit_price`, `line_total` — plus a computed total), and `expires_at = now + 30 min`. Link it to session/customer/retailer and store the `draft_id` back into `session_context` so the next turn knows a draft is awaiting confirmation.
* **Dispatch the draft as a confirmation request** ("Your order: 2 × Sugar @ Rs. 250 = Rs. 500. Reply YES to confirm.") and **pause the workflow** — no further order action until the customer replies.
* **Insufficient / partial stock at draft time (FR‑44):** if a matched product is out of stock or the quantity exceeds `stock_quantity`, don't silently draft it. **Default behavior: draft the in-stock subset, and clearly flag the unavailable/insufficient line(s) to the customer** (name the shortfall and offer the available quantity where relevant), rather than refusing the whole draft — this keeps the conversation moving. Comment this choice in code.

## Part 2 — Reply intent classification: confirm / reject / modify / cancel (FR‑46, FR‑50)

* When a message arrives and the session has a **pending, non-expired draft**, branch on classifying the reply into **CONFIRM / REJECT / MODIFY / CANCEL**. **Default: extend the Phase C `/extract-order-intent`** with these draft-reply intents (one Gemini surface, less drift) rather than adding a separate classifier. Handle English, Urdu, and Roman Urdu ("haan"/"ji"/"theek hai" = confirm; "nahi"/"cancel" = reject/cancel; "3 kardo"/"aur add karo" = modify).
* **CONFIRM** → Part 3. **REJECT / CANCEL** → set `DraftStatus.CANCELLED`, close the session (`AgentSessionStatus.COMPLETED` on a clean reject, `ABANDONED` only if it lapses without resolution), acknowledge to the customer. **MODIFY** → **default: full re-draft** from the new message (re-run Phase C matching → supersede the old `PENDING` draft with a fresh one) rather than in-place line edits — simpler and more robust; mark the superseded draft `CANCELLED`. Comment this choice.
* Keep monitoring for cancellation intent even mid-flow (FR‑50).

## Part 3 — Order finalization & inventory deduction (FR‑47, FR‑48, FR‑51, FR‑52)

* On CONFIRM, **re-validate stock at finalization time** (it may have dropped since drafting). If it no longer covers the draft, don't finalize blindly — notify the customer and re-draft the still-available subset (or cancel if nothing remains). Comment this.
* **Finalize atomically in a single Prisma `$transaction`:** flip `DraftOrder.draft_status → CONFIRMED`; create `Order` (`order_status = CONFIRMED`, `origin_channel` = the customer's platform per FR‑52, `total_amount`, unique `draft_id` link) + one `OrderItem` per line (`quantity`, `unit_price`, `line_total`); deduct each product's `stock_quantity` **and** write a `StockLedger` row (`change_type = SALE`, `reference_type = ORDER`, `reference_id = order_id`, negative `quantity_changed`). **Reuse the existing Module 4 atomic adjust-stock path** so low-stock notifications still fire. Any failure rolls the whole thing back — no half-finalized order, no phantom deduction.
* **Order status lifecycle (FR‑51):** enforce the allowed transitions. **Guard against double-confirmation** — a second CONFIRM on an already-finalized draft is a no-op (mirror the idempotent `is_processed` pattern).

## Part 4 — Automated confirmation message (FR‑49)

* As the final step of a successful finalization, send the customer an automated confirmation ("Order confirmed! …"), mark the session `COMPLETED`, and log it to `ConversationLog` (`sender_type = AGENT`, appropriate `source`).

## Part 5 — Draft order expiry (FR‑57)

* Enforce the 30-minute draft expiry: an expired draft → `DraftStatus.EXPIRED`, session closed, customer notified it lapsed and must restart; **retain the record for audit**, exclude from active processing.
* **Default enforcement: lazy expiry** — check `expires_at` when the next message for that session arrives (zero new infrastructure, consistent with the Phase C / vendor-score staleness approach; no scheduler exists yet). Structure it so a scheduled sweep could be added later for proactive notification. Note this tradeoff in your summary (lazy = the customer isn't proactively told if they go silent).

## Part 6 — Real outbound send (replace the `sendReplyToCustomer` stub)

* Replace the Phase B logging stub with a real WhatsApp Business API send, using `ChannelConnector.api_credentials` (`access_token`, `phone_number_id`) for tenant routing — **keep the existing `sendReplyToCustomer` seam** so the loop code doesn't change. Do **WhatsApp** this phase; leave a clear seam for Instagram.
* **Keep it demo-safe:** gate the real HTTP send behind a config flag (e.g. `OUTBOUND_SEND_MODE=live|stub`, default `stub`) so tests and offline demos run without live Meta credentials, exactly like `AI_STUB_MODE` on the ai-service.

## Part 7 — Tests (mirror the Phase C test conventions)

* **Draft creation:** ORDER intent with in-stock items → `DraftOrder` persisted (`PENDING`, correct `draft_content` + total, `expires_at ≈ now+30m`), confirmation dispatched, workflow paused.
* **Insufficient stock at draft (FR‑44):** quantity > stock → that line flagged, in-stock subset still drafted.
* **Confirm path:** pending draft + confirm reply → `Order` + `OrderItem`s created, `stock_quantity` deducted, `StockLedger` SALE row written, draft `CONFIRMED`, session `COMPLETED`, confirmation sent. Assert the deduction and the ledger row.
* **Reject / cancel path:** draft `CANCELLED`, no order, no stock change.
* **Modify path:** re-draft reflects the new quantity/items; superseded draft `CANCELLED`.
* **Multilingual replies:** confirm/reject/modify across English, Urdu, Roman Urdu samples you construct.
* **Expiry:** a draft past `expires_at` → `EXPIRED`, session closed, retained for audit, excluded from active processing; a later message starts fresh.
* **Atomicity / idempotency:** a forced mid-transaction failure rolls back cleanly (no partial order, no phantom deduction); a double CONFIRM on a finalized draft is a no-op.
* **Retailer isolation (FR‑54):** a draft/order for one retailer is never visible or actionable under another.
* Gemini-dependent classification blocks SKIP (not fail) on 403/429; the outbound `stub` mode + `AI_STUB_MODE` prove the finalization/deduction wiring offline. Add a `backend/scripts/test-module5-phaseD.ts` in the style of `test-module5-phaseC.ts`.

---

At the end, give me: a summary of what you built, the migration(s) you added, the default judgment calls you made (Parts 1–5) with one line each on the tradeoff, and how to run the Phase D test. **Out of scope:** analytics/KPIs over these orders (Module 6) and any retailer-facing order-history UI beyond what `ConversationLog` + `Order` already provide.
