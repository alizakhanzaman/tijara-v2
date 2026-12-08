# AI accuracy evaluation — run 2026-11-21 — model gemini-3.5-flash-lite

| NF ID | Metric | English | Urdu | Roman Urdu | Overall | Target | Pass/Fail |
|---|---|---|---|---|---|---|---|
| NF-12 | Planted co-purchase pairs found | n/a | n/a | n/a | 4/4 (100.0%) | 100% | Pass |
| NF-12 | Returned rules below thresholds | n/a | n/a | n/a | 0 | 0 | Pass |
| NF-13 | Eligible products where ARIMA MAE < baseline | n/a | n/a | n/a | 3/3 (100.0%) | >= 70% | Pass |
| NF-09 | Top-1 correct (in-catalogue mentions) | 98.0% | 94.0% | 92.0% | 94.7% | >= 90% each language | Pass |
| NF-09 | False matches (not-in-catalogue mentions) | 0/10 | 1/10 | 0/10 | 1/30 (3.3%) | <= 5% | Pass |
| NF-10 | Precision of accepted semantic matches (score >= 0.55) | 80.0% of 15 | 85.7% of 7 | 50.0% of 2 | 79.2% of 24 | >= 90% | Fail |
| NF-10 | Correct product accepted or offered as did-you-mean | 75.0% | 35.0% | 10.0% | 40.0% | >= 80% | Fail |
| NF-11 | Reply classification accuracy | 100.0% | 100.0% | 100.0% | 100.0% | >= 95% each language | Pass |
| NF-11 | Bare yes / haan / ok -> CONFIRM | 100.0% of 7 | 100.0% of 7 | 100.0% of 7 | 100.0% | 100% | Pass |
| NF-08 | Intent accuracy | 100.0% | 100.0% | 98.0% | 99.3% | >= 90% each language | Pass |
| NF-08 | Item/quantity F1 (ORDER messages) | 1.00 | 1.00 | 0.97 | 0.99 | >= 0.85 each language | Pass |

Test sets: scripts/eval-data/ts1..ts6 (DRAFT labels — review before the final run). Details: eval-results-2026-11-21-run2-before-nf10-fix.json
