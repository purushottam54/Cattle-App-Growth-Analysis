# Cattle App Growth Analysis

End-to-end product, marketing, and paywall experiment analysis on fictional cattle-marketplace app data (data up to 9 Dec 2026, IST), built with **DuckDB SQL**, **Excel**, and **Python**.

## Key Findings

- **Conversion drop (Q1):** Clean 7-day conversion fell from **6.55%** (`Sep 14–Oct 11`) to **3.68%** (`Nov 9–29`, **−2.86 pp**, 95% CI: `−3.30 to −2.43 pp`). Averaging both decomposition orders: **influencer mix dilution −1.96 pp**, **app 6.2 low-RAM payment failures −1.00 pp**, residual **+0.09 pp**. Fixing low-RAM v6.2 checkout (memory/crash cause is a hypothesis — no crash logs yet) recovers **~65 paid users/week** (`₹30,341/week` in 7 days).
- **Marketing budget (Q2):** After correcting a 3-day Meta spend error (Oct 13–15, `₹6.57 lakh` paise-as-rupees typo), actual Meta cost per install is **₹19.99** (not `₹47.34`). Plan for the extra **₹3 lakh** (starting `1 Jan 2027`): `M_BUYER ₹1,10,000`, `G_UAC_2 ₹90,000`, `G_UAC_1 ₹50,000`, `M_SELLER ₹25,000`, `TEST_BUDGET ₹15,000`, `REF_IN_APP ₹10,000` (`₹0` extra to `INF_REELS`). Expected 30-day paid users: **964–1,229** (cautious `+50%` to optimistic `+20%` CAC). Review dates: **15 Jan 2027** and **7 Feb 2027**.
- **Paywall A/B test (Q3):** Keep **paywall A** (`n=5,950` clean users). B boosts 30-day conversion by **+8.12 pp** (`29.50% → 37.63%`), but shifts buyers from ₹799 (12-month) to ₹149 (1-month), cutting 30-day net revenue per assigned user by **−₹30.21** (`₹141.54 → ₹111.33`, 95% CI: `−₹43.24 to −₹17.18`) — same direction across all 8 subgroups. Break-even needs **2.40 paid months** (**58.4%/month** manual renewal) or **14.6%** upgrading once to 12 months.

## Repository Structure

| File / Folder | Purpose |
| --- | --- |
| `analysis.sql` | Full DuckDB SQL audit, clean views, Q1–Q3 analyses, and `outputs/*.csv` exports |
| `analysis_submit.sql` | Shorter standalone submission SQL (no `COPY` statements; matches `analysis.sql` numbers) |
| `run.py` | Runs `analysis.sql` (or any passed `.sql` file) from a fresh in-memory DuckDB database |
| `outputs/` | 14 summary CSVs exported from `analysis.sql` |
| `build_dashboard.py` → `dashboard.xlsx` | 1-page Excel dashboard (aligned to `Nov 23–29` complete 7-day cohort) |
| `build_presentation_v2.py` → `presentation_fixed.pdf` | 6-slide executive presentation PDF |
| `build_notes_v2.py` → `notes_fixed.pdf` | 1-page notes PDF (project flow, data checks, assumptions, honest AI usage, next steps) |
| `notes.md` | Full working notes covering data checks, assumptions, AI usage, and follow-ups |
| `*.csv` | Raw fictional input tables (`users.csv`, `events.csv`, `payments.csv`, `paywall_test.csv`, `marketing_spend.csv`) |
| `Purushottam_sub/` | Clean 4-file submission copy |

## How to Reproduce

```bash
pip install duckdb openpyxl reportlab pymupdf tabulate

# 1. Run full SQL audit + analysis and refresh outputs/*.csv
python run.py

# Or run the short standalone submission SQL
python run.py analysis_submit.sql

# 2. Rebuild deliverables
python build_dashboard.py
python build_presentation_v2.py
python build_notes_v2.py
```

*Note: All numbers are reproducible from a fresh in-memory DuckDB database using relative paths. Data is fictional and contains no real customer records.*
