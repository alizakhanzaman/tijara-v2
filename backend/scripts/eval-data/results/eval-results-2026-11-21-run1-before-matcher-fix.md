# AI accuracy evaluation — run 2026-11-21 — model gemini-3.5-flash-lite

| NF ID | Metric | English | Urdu | Roman Urdu | Overall | Target | Pass/Fail |
|---|---|---|---|---|---|---|---|
| NF-09 | Top-1 correct (in-catalogue mentions) | 98.0% | 94.0% | 86.0% | 92.7% | >= 90% each language | Fail |
| NF-09 | False matches (not-in-catalogue mentions) | 0/10 | 1/10 | 0/10 | 1/30 (3.3%) | <= 5% | Pass |

Test sets: scripts/eval-data/ts1..ts6 (DRAFT labels — review before the final run). Details: eval-results-2026-11-21.json
