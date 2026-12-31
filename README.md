<p align="center">
  <img src="assets/banner.svg" alt="Cattle App Growth Analysis Banner" width="100%"/>
</p>

<p align="center">
  <a href="presentation_fixed.pdf"><img src="https://img.shields.io/badge/Presentation-6%20Slides%20PDF-1B1478?style=for-the-badge" alt="Presentation PDF"/></a>
  <a href="notes_fixed.pdf"><img src="https://img.shields.io/badge/Notes-1%20Page%20PDF-0097A7?style=for-the-badge" alt="Notes PDF"/></a>
  <a href="dashboard.xlsx"><img src="https://img.shields.io/badge/Dashboard-Excel%20(1%20Page)-0F4EE8?style=for-the-badge" alt="Excel Dashboard"/></a>
  <a href="analysis_submit.sql"><img src="https://img.shields.io/badge/SQL-DuckDB%20Standalone-3928C8?style=for-the-badge" alt="Standalone SQL"/></a>
</p>

---

## Executive Summary — Three Calls

All numbers are computed from cleaned data in **DuckDB** (duplicate rows, staff/test accounts, and a `₹6.57 lakh` Meta spend error removed).

| 🔵 Head of Product | 🟣 Marketing Manager | 🟢 Growth Manager |
| :--- | :--- | :--- |
| **Fix app 6.2 checkout on low-RAM phones (≤3 GB).** | **Keep Meta; put extra ₹3 lakh into proven channels.** | **Keep paywall A; do not ship B on Monday.** |
| **About 65 paid users/week recovered** (7-day window; `₹30,341/week`). | **964–1,229 expected 30-day paid users** (starts `1 Jan 2027`; reviews `15 Jan` & `7 Feb`). | **B loses `₹30.21` per user** in 30-day net revenue (`95% CI: −₹43.24 to −₹17.18`). |

---

## How the Project Flows

```mermaid
flowchart LR
    A["5 Raw CSVs\n(untouched inputs)"] --> B["analysis.sql\n(DuckDB via run.py)"]
    B --> C["outputs/*.csv\n(14 summary files)"]
    C --> D["dashboard.xlsx\n(1-page Excel view)"]
    C --> E["presentation_fixed.pdf\n(6-slide deck)"]
    B -.-> F["notes_fixed.pdf\n(1-page notes)"]

    style A fill:#F3F6FA,stroke:#DCE3EC,color:#1E293B
    style B fill:#EEF3FE,stroke:#0F4EE8,color:#0F4EE8,stroke-width:2px
    style C fill:#F3F6FA,stroke:#DCE3EC,color:#1E293B
    style D fill:#F3F6FA,stroke:#DCE3EC,color:#1E293B
    style E fill:#E8F5F7,stroke:#0097A7,color:#1B1478,stroke-width:2px
    style F fill:#E8F5F7,stroke:#0097A7,color:#1B1478,stroke-width:2px
```

> **Standalone SQL:** [`analysis_submit.sql`](analysis_submit.sql) is a shorter self-contained copy with no `COPY` statements — every reported number matches [`analysis.sql`](analysis.sql) exactly.

---

## Presentation Preview (6 Slides)

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="assets/slide_1.png" alt="Slide 1 — Three calls" width="100%"/>
      <br/><sub><b>1 / 6 — Three calls:</b> fix checkout, reallocate spend, keep A.</sub>
    </td>
    <td width="50%" valign="top">
      <img src="assets/slide_2.png" alt="Slide 2 — Conversion drop" width="100%"/>
      <br/><sub><b>2 / 6 — Conversion fell 2.86 points, not to 4%:</b> 6.55% → 3.68% (complete 7-day weeks).</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="assets/slide_3.png" alt="Slide 3 — Waterfall decomposition" width="100%"/>
      <br/><sub><b>3 / 6 — Causes:</b> influencer mix (−1.96 pts) and app 6.2 on low-RAM (−1.00 pts).</sub>
    </td>
    <td width="50%" valign="top">
      <img src="assets/slide_4.png" alt="Slide 4 — Marketing budget split" width="100%"/>
      <br/><sub><b>4 / 6 — Put the extra ₹3 lakh into proven channels:</b> 964–1,229 paid users.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="assets/slide_5.png" alt="Slide 5 — Paywall test" width="100%"/>
      <br/><sub><b>5 / 6 — Keep paywall A:</b> +8.12 pts conversion vs −₹30.21 net revenue/user.</sub>
    </td>
    <td width="50%" valign="top">
      <img src="assets/slide_6.png" alt="Slide 6 — Action plan and limits" width="100%"/>
      <br/><sub><b>6 / 6 — Action plan:</b> owners, dates, success checks, and 3 data limits.</sub>
    </td>
  </tr>
</table>

---

## How to Run

### 1. Prerequisites

- **Python 3.10+** (tested on Python 3.12 on Windows)
- Install packages:

```bash
pip install duckdb openpyxl reportlab pymupdf tabulate
```

> **Note:** `build_presentation_v2.py` and `build_notes_v2.py` load Windows **Segoe UI** fonts (`C:\Windows\Fonts\segoeui*.ttf`) so the `₹` rupee symbol renders cleanly.

### 2. Clone the Repository

```bash
git clone https://github.com/purushottam54/Cattle-App-Growth-Analysis.git
cd Cattle-App-Growth-Analysis
```

### 3. Run the Full Pipeline

Every run starts from a **fresh in-memory DuckDB database** reading the CSVs by relative path — nothing is typed by hand.

```bash
# Step 1: Run full SQL audit, clean views, Q1-Q3 queries & refresh outputs/*.csv
python run.py

# Step 2: Rebuild 1-page Excel dashboard (close dashboard.xlsx in Excel first)
python build_dashboard.py

# Step 3: Rebuild 6-slide presentation PDF (outputs presentation_fixed.pdf)
python build_presentation_v2.py

# Step 4: Rebuild 1-page notes PDF (outputs notes_fixed.pdf)
python build_notes_v2.py
```

### 4. Quick SQL-Only Run (Submission Script)

To run only the short standalone SQL file (`analysis_submit.sql`, no `COPY` statements):

```bash
python run.py analysis_submit.sql
```

Or run it directly with the DuckDB CLI:

```bash
duckdb :memory: < analysis_submit.sql
```

### 5. Quick Sanity Check (Expected Key Outputs)

After running `python run.py`, confirm these core figures appear in the output:

| Check | Expected Value |
| :--- | :--- |
| Clean cohort users (`users_clean`) | `77,025` |
| 7-day conversion (`Sep 14–Oct 11` → `Nov 9–29`) | `6.55%` → `3.68%` (`−2.86 pp`) |
| App 6.2 low-RAM payment success vs 6.1 | `29.6%` vs `78.5%` |
| Extra ₹3 lakh expected paid users (`+50%` / `+20%` CAC) | `964` to `1,229` |
| Paywall B − A (30d conv / 30d net rev per user) | `+8.12 pp` / `−₹30.21` (`n=5,950`) |

---

## Data Checks & Notes

| Issue Found | Rows Affected | Action Taken | Impact (Before → After) |
| :--- | :--- | :--- | :--- |
| Same gateway txn ID twice (2–89s apart) | `316` extra rows | Kept earliest row | Rev `₹33.63L → ₹32.44L` (`−₹1.19L`); all payers `−₹1.51L` |
| Staff / test accounts (`is_internal = 1`) | `140` users; `124` pay; `20` test | Excluded everywhere | Paid `6,941 → 6,819`; conv `9.00% → 8.85%`; rev `−₹59,981` |
| Pre-10 Sep signups (not in `users.csv`) | `2,941` rows (`2,537` users) | Flagged; outside cohort | Avoided wrong `11.71%` conv; `₹10.49L` in total only |
| Payments saved in UTC time | `832` looked pre-signup | Added `5h 30m` (to IST) | Pre-signup payments dropped `832 → 0` |
| Repeated app event IDs | `5,445` extra rows (`1.5%`) | Kept 1 row per event ID | No payment change; cleaned funnel counts |
| Mixed state spellings and blanks | `6,285` users (`1,088` blank) | Standardized; blank = `Unknown` | No payment change; kept every real user |
| Paywall users in both A and B | `70` users (`11` after 1 Nov) | Dropped main; 1st-row check | Main `n=5,950`; sensitivity `n=6,020` (same result) |
| Meta buyer spend 100× (13–15 Oct) | `3` rows | Divided spend by `100` | Spend `₹19.11L → ₹12.54L`; Meta CPI `₹47.34 → ₹19.99` |
| Ad platforms over-count installs | All `6` paid / ref campaigns | Used actual signups | Google/Meta/Ref `1.14–1.15×`; Inf. `1.46×` (`₹8.99` vs `₹6.17`) |

<details>
<summary><b>View 1-page Notes PDF preview (notes_fixed.pdf)</b></summary>
<br/>
<img src="assets/notes_preview.png" alt="1-page Assignment Notes Preview" width="100%"/>
</details>

---

## Repository Structure

| File / Folder | Purpose |
| :--- | :--- |
| [`analysis.sql`](analysis.sql) | Full DuckDB SQL audit, clean views, Q1–Q3 analyses, and `outputs/*.csv` exports |
| [`analysis_submit.sql`](analysis_submit.sql) | Shorter standalone submission SQL (no `COPY` statements) |
| [`run.py`](run.py) | Runs `analysis.sql` (or any passed `.sql` file) on a fresh in-memory DuckDB database |
| [`outputs/`](outputs/) | 14 summary CSVs exported directly from `analysis.sql` |
| [`build_dashboard.py`](build_dashboard.py) → [`dashboard.xlsx`](dashboard.xlsx) | 1-page Excel dashboard aligned to the `Nov 23–29` complete 7-day cohort |
| [`build_presentation_v2.py`](build_presentation_v2.py) → [`presentation_fixed.pdf`](presentation_fixed.pdf) | 6-slide executive presentation PDF |
| [`build_notes_v2.py`](build_notes_v2.py) → [`notes_fixed.pdf`](notes_fixed.pdf) | 1-page notes PDF (flow, data checks, assumptions, honest AI usage, next steps) |
| [`notes.md`](notes.md) | Full working notes (markdown) |
| `*.csv` | Raw fictional inputs (`users.csv`, `events.csv`, `payments.csv`, `paywall_test.csv`, `marketing_spend.csv`) |
| `assets/` | Banner SVG and rendered PNG previews used in this README |
| `Purushottam_sub/` | Clean 4-file submission folder copy |

---

## Key Limits

- **No crash or gateway logs:** The app 6.2 memory/crash explanation on ≤3 GB phones is a **hypothesis** until logs are checked.
- **No renewals in export:** Paywall B's 12-month outcome depends on real monthly renewals (`58.4%/month` manual renewal or `14.6%` upgrading once to 12 months needed to tie A).
- **No fee or cost data:** Marketing metrics report **net revenue per ₹1 of ad spend**, not profit, and cannot isolate paid-vs-organic cannibalization.

---

<p align="center">
  <sub><b>Data up to 9 Dec 2026 (India time)  •  Fictional dataset  •  Honest AI usage documented in <a href="notes_fixed.pdf">notes_fixed.pdf</a></b></sub>
</p>
