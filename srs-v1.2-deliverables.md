# Implementation deliverables for SRS/SDS v1.2

**Project:** Tijara (FYP-II) · **Date:** 21 November 2026
**From:** the implementation session (`backend/`, `ai-service/`) · **For:** the documentation session updating `Tijara-SRS-SDS-v1.2.docx`
**Code state:** branch `redesign/bottle-green` (Task 1 `3d30413`, Task 2 `63fe9c5`, Task 3 `643b8d4` + `90c32e5`, Task 4 `54f917e`)

Attached with this file: `ai-prompts.md` (Task 4) and `eval-results-2026-11-21.md` (Task 3 raw results).

---

## Task 1 — Pinned Gemini model

**Pinned model ID: `gemini-3.5-flash-lite`** (both `GEMINI_MODEL` and `VISION_MODEL`; code default `DEFAULT_MODEL` in `ai-service/main.py`).

It is **not** `gemini-3.6-flash`. Please update **OE-6, CON-4, Table 158, Appendix H and the revision history**.

Why not 3.6-flash:
- `gemini-3.6-flash` (version `3.6-flash-07-2026`) exists, but returned *503 "model is experiencing high demand"* on every attempt during testing.
- Its free-tier quota (~20 requests/day) is far too small for the accuracy evaluation (~280 calls).
- `gemini-flash-lite-latest` (the alias in use before) currently resolves to `gemini-3.5-flash-lite`, so pinning it keeps behaviour unchanged.
- Flash-Lite is multimodal, so one model covers text and image orders.

Checks after pinning: `test-module5-phaseC.ts` passed (live intent block 15/15 across English, Urdu and Roman Urdu); `test-module5-phaseD.ts` passed (one outdated block was updated to the current merge-into-draft behaviour).

---

## Task 2 — Two customers confirming the last unit

**Approach the code uses: a conditional atomic update inside one database transaction — no `SELECT … FOR UPDATE`.**

```sql
UPDATE product SET stock_quantity = stock_quantity - q
WHERE product_id = ? AND retailer_id = ? AND stock_quantity >= q
```

Stock is deducted **before** the Order row is inserted (the order ID is generated first so the stock-ledger rows can reference it), and products are always processed in the same order. If the update changes 0 rows, the transaction rolls back.

**Fix needed: YES.** The previous code read the stock with a plain SELECT and then wrote an absolute value, after inserting the order. In a last-unit race MySQL detected a **deadlock** and killed one transaction: nothing was oversold, but the losing customer got an error instead of the "sold out" reply, and a losing manual order returned HTTP 500. Fixed for agent orders and for manual orders (`POST /orders/manual`, loser now gets a clean 409).

**Wording note for FR-48, Algorithm 4 and BR-23.** The losing confirmation rolls back, so its draft is never confirmed. The agent then **marks that draft CANCELLED and sends a new PENDING draft** with the items that are still available, listing what was removed ("Sugar — no longer available in that quantity (0 left)"). If nothing is left, it replies that none of the items are available and asks the customer to start a new order. Suggested wording: *"the second confirmation rolls back; the customer is told the item has sold out and is sent a new draft of the remaining items (or asked to start a new order if none remain)."*

**Test: `backend/scripts/test-module5-race.ts`** (offline, 10 rounds per scenario). Output:

```text
[A] Two PENDING drafts, stock 1, finalize both with Promise.all (10 rounds)
   round 0: A=finalized B=restock_needed orders=1 sugar_stock=0
   loser reply (round 0):
     | Stock changed since your draft, so I've updated it:
     | • 2 × Rice0 @ Rs. 400 = Rs. 800.00
     | Total: Rs. 800.00
     | Removed:
     | • Sugar0 — no longer available in that quantity (0 left).
     | Order ref: #D4A4A344
     | Reply YES to confirm.
  PASS: exactly one Order created (10/10 rounds)
  PASS: stock ends at 0, never -1 (10/10)
  PASS: losing finalize rolled back — draft still PENDING (10/10)
  PASS: losing finalize reports restock_needed (10/10)
  PASS: loser told the item is no longer available (10/10)
  PASS: loser re-offered the remaining items only (10/10)
[B] Two manual orders for the last unit with Promise.all (10 rounds)
   round 0: rejected/fulfilled codes=409 orders=1 stock=0
  PASS: exactly one manual order created (10/10)
  PASS: stock ends at 0, never -1 (10/10)
  PASS: loser rejected with a clean 409/400 (10/10)
ALL PASSED ✅
```

Against the old code the same test failed 4 checks (a deadlock in all 10 rounds). All other stock-related test suites still pass.

---

## Task 3 — AI accuracy tests (NF-08 to NF-13)

**Run date:** 21 November 2026 · **Model:** `gemini-3.5-flash-lite` · **Script:** `backend/scripts/eval-ai-accuracy.ts` · **Test sets:** `backend/scripts/eval-data/ts1…ts6`

**Final run (after the NF-10 fix), NF-08 to NF-11.** NF-12 and NF-13 were not re-run in this pass; their figures below are from the earlier run the same day (TS-5 / TS-6, code unchanged for those modules).

| NF ID | Metric | English | Urdu | Roman Urdu | Overall | Target | Pass/Fail |
|---|---|---|---|---|---|---|---|
| NF-08 | Intent accuracy | 100.0% | 100.0% | 98.0% | 99.3% | ≥ 90% each language | Pass |
| NF-08 | Item/quantity F1 (ORDER messages) | 1.00 | 1.00 | 0.97 | 0.99 | ≥ 0.85 each language | Pass |
| NF-09 | Top-1 correct (in-catalogue mentions) | 98.0% | 94.0% | 100.0% | 97.3% | ≥ 90% each language | Pass |
| NF-09 | False matches (not-in-catalogue mentions) | 0/10 | 1/10 | 0/10 | 1/30 (3.3%) | ≤ 5% | Pass |
| NF-10 | Precision of accepted semantic matches (score ≥ 0.55) | 75.0% of 16 | 92.3% of 13 | 85.7% of 14 | 83.7% of 43 | ≥ 90% | Fail |
| NF-10 | Correct product accepted or offered as "did you mean" | 70.0% | 75.0% | 70.0% | 71.7% | ≥ 80% | Fail |
| NF-11 | Reply classification accuracy | 100.0% | 100.0% | 100.0% | 100.0% | ≥ 95% each language | Pass |
| NF-11 | Bare yes / haan / ok → CONFIRM | 100% of 7 | 100% of 7 | 100% of 7 | 100.0% | 100% | Pass |
| NF-12 | Planted co-purchase pairs found (earlier run) | n/a | n/a | n/a | 4/4 (100%) | 100% | Pass |
| NF-12 | Returned rules below thresholds (earlier run) | n/a | n/a | n/a | 0 | 0 | Pass |
| NF-13 | Eligible products where ARIMA MAE < baseline (earlier run) | n/a | n/a | n/a | 3/3 (100%) | ≥ 70% | Pass |

**Result: 5 of 6 requirements pass (NF-08, NF-09, NF-11, NF-12, NF-13). NF-10 improved substantially but still fails.**

### Test-set labels — reviewed (TBD-07 can be closed)
A team member reviewed every row of TS-1 to TS-4 (480 labels) and confirmed all of them: **0 corrections** (TS-1 0/150, TS-2 0/180, TS-3 0/60, TS-4 0/90). The DRAFT marking was removed. TS-5 and TS-6 are generated synthetic/seed data and need no label review.

### NF-10 fix (option a: translate, then search)
- When tier-1 keyword matching finds no match, Gemini translates the customer's product mention into a short English product name (**new prompt P-7**, `POST /translate-mention`, JSON mode, `gemini-3.5-flash-lite`). The semantic search runs on both the original and the English text and keeps the higher score.
- The extra Gemini call happens **only on a tier-1 miss** (once per semantic lookup), in parallel with the original search; if it fails, the original result is used.
- Thresholds (0.55 / 0.40), the embedding model (CON-5 / OE-5) and all targets are unchanged.

| NF-10 metric | Before the fix | After the fix |
|---|---|---|
| Precision of accepted matches | 79.2% of 24 | 83.7% of 43 |
| Correct product accepted or "did you mean" | 40.0% | 71.7% |
| — Urdu / Roman Urdu coverage | 35.0% / 10.0% | 75.0% / 70.0% |

The fix also raised NF-09 Roman Urdu from 92.0% to 100.0%.

### Why NF-10 still fails
The language gap is largely closed (Urdu and Roman Urdu are now close to English). The remaining misses are the embedding model confusing **neighbouring products even in English**: "roti flour" → Gram Flour (Besan) instead of Wheat Flour (Atta); "clarified butter" → Butter instead of Desi Ghee; "Peshawari sandals" → Women's Khussa; "men's suit" → Waistcoat; and missing world knowledge ("yellow spice" not linked to Turmeric, "curd" not linked to Yogurt). These cause all 7 wrong accepts. Lowering the thresholds would cut precision, so it is not a fix.
**Further options** (decision for the team / supervisor): (b) a stronger multilingual embedding model (e.g. multilingual-e5 or LaBSE), which changes CON-5 / OE-5; or (c) a Gemini re-rank of the top-3 semantic candidates (one more call and prompt).

### Earlier fix — NF-09 (kept for the revision history)
The first run gave NF-09 **82.7% top-1 and 10% false matches (Fail)**. Two causes were fixed before the later runs: (1) tier-1 keyword matching returned the first product whose keyword appeared anywhere in the mention (e.g. "ata" inside "tamatar" → Tomatoes); it now scores whole-word matches and passes ties to the semantic tier. (2) The keyword-generation prompt (P-1) contained an example word that Gemini copied into unrelated products; it was rewritten.

### Notes for Table 170 / 171
- Result files: `eval-results-2026-11-21.md` (final, NF-08 to NF-11), `…-run2-before-nf10-fix.md` (before NF-10 fix, all six NFs), `…-run1-before-matcher-fix.md` (first run).
- Keywords for the TS-2 catalogue were reused from the saved set, so before/after differences come only from the code change.
- NF-13 has a narrow margin on one product (Sugar: ARIMA MAE 0.74 vs baseline 0.75).
- Test sets: TS-1 150 messages (50 per language, 24% misspelled); TS-2 40-product catalogue, 150 mentions + 30 not-in-catalogue; TS-3 60 paraphrases; TS-4 90 replies (21 bare yes/haan/ok); TS-5 60 synthetic orders with 4 planted pairs + 1 below-threshold decoy; TS-6 the four Module 9 demo-seed products, 24 weeks, last 4 held out (3 eligible).
- After the fix, `test-module5-phaseC.ts` and `test-module5-phaseD.ts` both pass fully live (Phase D 46/46).

---

## Task 4 — Prompt text for Appendix H

See the attached **`ai-prompts.md`**. It gives, for P-1 to P-7: the model variable, whether JSON mode is on (no response schema is used on any call), the exact prompt text with `{placeholders}`, and the exact output field names. P-1, P-2, P-3 and P-5 were checked character-for-character against the code.

Points to check in Appendix H:
- **P-1 changed on 21 Nov 2026** (Task 3); the new text is documented and the old text is included for the revision history. Gemini now returns `english`, `urdu_script`, `roman_urdu`, `misspellings`; the endpoint still returns `keywords` and `language`.
- **P-3** returns `items` with only `product_mention` and `quantity`, and only for MODIFY; REJECT and CANCEL mean the same action.
- **P-4** is built in two parts: the backend's `buildContextPrompt` (business context + the "do not greet again" instruction, added only after the customer has been greeted, + the "never claim an order is confirmed" instruction, always added) and the ai-service wrapper.
- **P-5** uses `VISION_MODEL` (also `gemini-3.5-flash-lite`).
- **P-6**: the vendor and all figures are chosen by the backend; Gemini only writes the justification.
- **P-7 is new (21 Nov 2026, NF-10 fix)**: `POST /translate-mention`, `GEMINI_MODEL`, JSON mode, output field `english`. Add it to Appendix H and the revision history. Appendix H now has seven prompts, not six.

---

## Checklist

- [x] Task 1: model ID pinned and reported — `gemini-3.5-flash-lite`
- [x] Task 2: race handling confirmed (conditional update); fix applied; test passing
- [x] Task 3: labels reviewed (0 corrections), NF-10 fix applied, final run done — NF-10 still fails (reason and options above)
- [x] Task 4: `ai-prompts.md` produced, now with P-7
- [ ] Documentation updated for: OE-6, CON-4, Table 158, Appendix H, revision history (Task 1); FR-48, Algorithm 4, BR-23 wording (Task 2); Table 170, Table 171, close TBD-07, NF-10 failure note (Task 3); Appendix H incl. new P-7 (Task 4)
