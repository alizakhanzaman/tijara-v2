# AI accuracy evaluation — NF-08 to NF-11 (after the NF-10 fix)

**Run date:** 21 November 2026 · **Model:** `gemini-3.5-flash-lite` (pinned; `GEMINI_MODEL` and `VISION_MODEL`)
**Script:** `backend/scripts/eval-ai-accuracy.ts --only=ts1,ts2,ts3,ts4` against the real ai-service (not stub mode) · **Gemini calls:** 347
**Thresholds:** accept 0.55 / "did you mean" 0.40 (unchanged) · **Embedding model:** `paraphrase-multilingual-MiniLM-L12-v2` (unchanged)
**Scope:** NF-08 to NF-11 only. NF-12 and NF-13 are still pending and were not re-run (TS-5 and TS-6 not run).

## Results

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
| NF-12 | Co-purchase pairs / rules below threshold | — | — | — | — | — | Pending (not re-run) |
| NF-13 | ARIMA MAE vs baseline | — | — | — | — | — | Pending (not re-run) |

**Result: NF-08, NF-09 and NF-11 pass. NF-10 improves substantially but still fails both targets.**

## Test-set labels

TS-1 to TS-4 were reviewed row by row by a team member (`review/TS1-TS4-label-review-REVIEWED.xlsx`). All 480 labels were confirmed and none were corrected: **TS-1 0 of 150, TS-2 0 of 180, TS-3 0 of 60, TS-4 0 of 90.** The DRAFT marking was removed from the four JSON files.

## The NF-10 change (option a)

- **What:** when tier-1 keyword matching finds no match, Gemini translates the customer's product mention into a short English product name (new prompt **P-7**, `POST /translate-mention`, JSON mode, `gemini-3.5-flash-lite`). FAISS is searched with both the original text and the English text, and the higher top score is kept. The 0.55 / 0.40 thresholds are then applied unchanged.
- **When the extra Gemini call happens:** once per tier-2 (semantic) lookup, i.e. only for mentions that tier-1 could not match. It runs in parallel with the search on the original text. If Gemini fails (quota, 503) or returns the same text, the original-text result is used.
- **Files touched:** `ai-service/main.py` (endpoint + prompt), `backend/src/modules/agent/agent.aiClient.ts` (client call), `backend/src/modules/agent/matching.service.ts` (`semanticSearch`, used by `matchMention`), `backend/scripts/eval-ai-accuracy.ts` (TS-3 uses the same search), `docs/ai-prompts.md` (P-7).

## NF-10 before and after

| Metric | Language | Before (run 2) | After (this run) |
|---|---|---|---|
| Precision of accepted matches | English | 80.0% of 15 | 75.0% of 16 |
| | Urdu | 85.7% of 7 | 92.3% of 13 |
| | Roman Urdu | 50.0% of 2 | 85.7% of 14 |
| | **Overall** | **79.2% of 24** | **83.7% of 43** |
| Correct product accepted or "did you mean" | English | 75.0% | 70.0% |
| | Urdu | 35.0% | 75.0% |
| | Roman Urdu | 10.0% | 70.0% |
| | **Overall** | **40.0%** | **71.7%** |

Before = `eval-results-2026-11-21-run2-before-nf10-fix.md` (same test sets, same keyword set, same model). The translation path decided 42 of the 60 TS-3 queries. The change also lifted NF-09 Roman Urdu from 92.0% to 100.0%, because tier-2 now resolves the Roman-Urdu mentions tier-1 misses.

## Why NF-10 still fails

The language gap is largely closed: Urdu and Roman-Urdu coverage went from 35% / 10% to 75% / 70%, close to English. The remaining 17 misses are **the embedding model confusing neighbouring products even in English**, which translation cannot fix:

- **Near-neighbours in the same category:** "Roti flour" → Gram Flour (Besan) instead of Wheat Flour (Atta) (3 queries, all accepted wrongly); "clarified butter" → Butter instead of Desi Ghee; "Peshawari sandals" → Women's Khussa; "Mens suit" → Waistcoat or Kids' Shalwar Kameez instead of Men's Shalwar Kameez; "red lentils" → Chana Daal instead of Masoor Daal.
- **Missing world knowledge:** "yellow spice" is not linked to Turmeric; "curry chili" goes to Vermicelli; "curd" does not reach Yogurt (0.31); "head covering scarf/veil" does not reach Chiffon Dupatta (one of them was accepted as Chana Daal).

These account for all 7 wrong accepts (precision) and most of the coverage misses. Lowering the thresholds would trade precision for coverage, so it is not a fix; the targets were not changed.

**What would fix it** (decision for the team / supervisor):
- (b) a stronger multilingual embedding model (e.g. multilingual-e5 or LaBSE), which changes CON-5 / OE-5; or
- (c) a Gemini re-rank of the top-3 FAISS candidates (one more call per tier-2 lookup, a new prompt).

## Notes

- 15 of the 60 TS-3 queries would also be caught by tier-1 keywords in the real agent (en-04, en-06, en-11, en-13, en-16, ur-04, ur-05, ur-14, ur-15, ur-16, ur-17, ru-04, ru-06, ru-10, ru-11). TS-3 still scores them on the semantic tier alone, as NF-10 requires.
- Keywords for the TS-2 catalogue were reused from the saved set (no new keyword generation), so before/after differences come only from the code change.
- Regression after the change: `test-module5-phaseC.ts` passes fully live (15/15 intents + full loop) and `test-module5-phaseD.ts` passes 46/46 live, including the multilingual block L.
- Details per item: `eval-results-2026-11-21.json`.
