# Assignment Notes (Draft — Final PDF limit: 1 page)

## Data checks (Question 4)

All raw CSVs remain untouched in `raw_*` tables in `analysis.sql` (relative paths from project root; `app_version` loaded as `VARCHAR`). Clean views built: `users_clean` (77,025 rows), `events_clean` (361,889 rows), `payments_clean` (13,031 external rows; 10,154 cohort rows), `paywall_clean` (main: 5,950 rows), `paywall_first_assignment` (sensitivity: 6,020 rows), `marketing_clean` (600 rows).

| Problem | Rows affected | Action taken | Cohort paid users (before → after) | Cohort conv. % (before → after) | Cohort net revenue (before → after) | All-payer net revenue (before → after) |
|---|---:|---|---|---|---|---|
| **Duplicate `gateway_txn_id`** (webhook retry, 2–89s apart; same user/plan/amount/status) | 316 extra rows (252 cohort, 64 pre-export) | Keep earliest attempt per `gateway_txn_id` | 6,941 → 6,941 (0) | 9.00% → 9.00% | ₹3,362,965 → ₹3,244,303 (−₹118,662) | ₹4,443,960 → ₹4,293,459 (−₹150,501) |
| **Internal/test accounts** (`is_internal = 1`) | 140 users; 1,124 raw events (1,100 dedup); 124 payments (122 users); 20 paywall rows | Exclude across all clean views | 6,941 → 6,819 (−122) | 9.00% → 8.85% (−0.15 pp) | ₹3,244,303 → ₹3,184,322 (−₹59,981) | ₹4,293,459 → ₹4,233,478 (−₹59,981) |
| **Pre-export payers** (`user_id` 300,037–499,996, not in `users.csv`, 0 events) | 2,941 raw rows (2,537 users) | Flag `in_users_table = FALSE` in `payments_clean`; exclude from cohort conversion | Naive trap: 9,037 vs 6,819 | Naive trap: 11.71% vs 8.85% | Excluded from cohort (₹1,049,156 kept in all-payer total) | Kept (valid revenue; post-dedup) |
| **UTC timestamps in `payments.csv`** (`created_at_utc`) | 832 rows looked pre-signup before fix; 0 after | Add `+05:30` to create `created_at_ist` | No total change; fixes weekly/day boundaries | No total change | No total change | No total change |
| **Duplicate `event_id` in `events.csv`** (exact duplicates, 0 conflicts) | 5,445 extra rows (1.5%) | Keep 1 row per `event_id` | No payment impact | No payment impact | No payment impact | No payment impact |
| **State spelling variants & blanks** (`UP`, `uttar pradesh`, `MP`, nulls) | 6,285 users (5,197 spellings + 1,088 blanks) | Standardize to `Uttar Pradesh`, `Madhya Pradesh`; blanks → `Unknown` | No payment impact | No payment impact | No payment impact | No payment impact |
| **Paywall test cross-overs** (all 70 dup users saw both A and B; all 11 rows after Nov 1 are `rn = 2` second assignments) | 70 users (140 rows total; 11 post-Nov-1) | **Main:** exclude all 70 (`paywall_clean`: 5,950 users). **Sensitivity:** keep first assignment (`paywall_first_assignment`: 6,020 users) | Both keep 100% inside Oct 12–Nov 1; both split 49.98% B | Repeats do not clearly cluster by date (20/21 days, 0–6/day), `app_version` (all `6.1`), or RAM tier (`high` 0.94%, `low` 0.92%, `mid` 1.53%; χ² = 4.56, p = 0.102) | — | — |
| **`M_BUYER` Oct 13–15 spend ~100× normal** (CPI ₹1,861–₹1,996 vs ₹18.07 median; paise entered as rupees) | 3 rows (`marketing_spend.csv`) | Divide `spend_inr` by 100 in `marketing_clean` | Spend fix: ₹1,910,613.82 → ₹1,254,067.32 (−₹656,546.50) | `M_BUYER` spend: ₹873,796.64 → ₹217,250.14 | — | — |
| **Ad-platform install over-reporting** (`platform_installs` > actual signups, Sep 10–Dec 9) | All 6 paid/referral campaigns | Use actual non-internal signups for CAC/ROI in Q2 | Google/Meta/Referral: 1.14–1.15×; Influencer (`INF_REELS`): **1.46×** | — | — | — |

**Checked & clean (no action needed):** `users.csv` duplicate `user_id` (0), `acquisition_channel` vs `campaign_id` mismatches (0), `plan` vs `amount_inr` mismatches (0), unknown/pre-signup events (0), missing days inside event/payment app-version windows (0), raw `app_version` text (`6.0`, `6.1`, `6.2` only — no `6.10`), `marketing_spend.csv` missing days/campaigns/duplicates/nulls (0). `INF_REELS` spend jump starting Oct 28 is a real scale-up (impressions & installs rose proportionally; CPI stayed ₹6.26 → ₹6.15), kept as-is. **Key product anomaly spotted (not a data bug):** payment success rate (`success` + `refunded`) is 74.4% on v6.0 and 74.7% on v6.1, vs **53.9% on v6.2** (Nov 9–Dec 9).

## Key findings so far (Q1 Conversion — clean views, DuckDB SQL)
- **Headline 7-day conversion:** Fell **−2.86 pp** (95% CI: −3.30 to −2.43 pp), from **6.55%** (`Sep 14–Oct 11`, 4 full wks, n=18,455) to **3.68%** (`Nov 9–Nov 29`, 3 full wks, n=22,466). Early-Oct looked inflated because **Oct 12–25** ran Paywall B (+1.24 pp vs baseline), HoP chart excluded refunds & internals, and **Nov 30/Dec 7** lack 7-day maturity (only 54.22% of eventual payers pay within 7d).
- **Decomposition (Shapley average of Order A & B, range in brackets):**
  - Signup mix (influencer 9.2% → 43.8%): **−1.96 pp** (range: −1.69 to −2.22 pp)
  - Low-RAM rate drop (app 6.2 payment failure): **−1.00 pp** (range: −0.75 to −1.25 pp)
  - Mid/High-RAM residual (no evidence of another cause): **+0.09 pp** (range: +0.08 to +0.11 pp); every campaign's 95% CI includes 0.
- **Weekly paid-user volume (`[Q1.6d]`):** Influencer *added* paid users (3.0 → 30.7/wk; signups 423.5 → 3,277.7/wk). Non-influencer signups stayed flat (4,190.3 → 4,211.0/wk), while non-influencer 7d paid users fell **299.0 → 245.0/wk (−54.0/wk)**.
- **v6.2 low-RAM finding (`[Q1.7a]`–`[Q1.8]`):** Over `Nov 9–Dec 9`, attempt success on `low` RAM is **29.60%** (6.2) vs **78.46%** (6.1), while `mid`/`high` match or beat 6.1 (74.19%/75.51%). *Hypothesis:* memory/crash/SDK issue on ≤3 GB devices — we have **no crash logs or gateway error codes** to prove the root cause yet.
- **Recovery estimate (`[Q1.8]`, ₹466.98 avg cohort net rev/paid user):**
  - Full 7d signup cohort (`Nov 16–Nov 29`, 2 full wks): **288 ÷ 2 = 144.0 users/wk** × (82.97% − 37.85%) = **65.0 paid users/wk** (~**₹30,341/wk**).
  - Steady full 7d week (`Nov 23` wk alone): **155 users/wk** × (82.97% − 38.71%) = **68.6 paid users/wk** (~**₹32,034/wk**).
  - All-cohort payment-week basis (`Nov 23–Dec 6`, incl. days 8–30+ payers): **630 ÷ 2 = 315.0 v6.2-only users/wk** (28 mid-week 6.1→6.2 upgraders assigned to 6.1) × (81.78% − 42.22%) = **124.6 paid users/wk** (~**₹58,188/wk**).

## Key findings so far (Q2 Marketing — clean views & matching dates)
- **Fact-check of "Influencer ₹6, Meta ₹47" (`[Q2.0]`):** Influencer raw platform CPI is **₹6.17** (over-claims installs **1.46×**; actual cost/signup is **₹8.99**). Meta raw platform CPI is **₹47.34** solely because of the **₹656,546.50** `M_BUYER` Oct 13–15 paise bug; clean Meta platform CPI is **₹19.99**.
- **30-day campaign ranking — net revenue per ₹1 of ad spend (`Sep 10–Nov 9`, `[Q2.1b]`):** `REF_IN_APP` (**₹83.37** CAC, **₹5.30**) > `M_BUYER` (**₹202.66**, **₹2.28**) ≈ `G_UAC_2` (**₹202.34**, **₹2.24**) > `G_UAC_1` (**₹217.98**, **₹2.10**) > `M_SELLER` (**₹230.31**, **₹1.92**) >> `INF_REELS` (**₹507.75**, **₹0.91** — below ₹1). *Note:* 30-day CAC mostly comes from signups before the 9 Nov v6.2 bug (60 of 61 signup days); post-9 Nov 7d CAC is higher across all healthy campaigns (`[Q2.2a]`, `[Q2.5]`).
- **Influencer scale-up (`[Q2.3]`):** 7.2× spend jump (`₹553 → ₹3,971/day` on Oct 28) did **not** worsen 7d CAC (`₹948.19 → ₹893.52`); `INF_REELS` **did not pay back at either spend level we observed** (₹0.47 and ₹0.54 net revenue per ₹1 in 7d; ₹0.91 in 30d).
- **Meta split (`[Q2.4]`):** Do not judge Meta as one channel — `M_BUYER` beats `M_SELLER` on CPS (**₹20.75 vs ₹25.22**), 30d CAC (**₹202.66 vs ₹230.31**), 12m plan mix (**54.0% vs 50.1%**), and net revenue per ₹1 of ad spend (**₹2.28 vs ₹1.92**), though both exceed ₹1.
- **Extra ₹3 lakh/month split starting 1 Jan 2027 (`[Q2.5]`–`[Q2.5c]`):** `M_BUYER` ₹1,10,000 | `G_UAC_2` ₹90,000 | `G_UAC_1` ₹50,000 | `M_SELLER` ₹25,000 | `TEST_BUDGET` ₹15,000 | `REF_IN_APP` ₹10,000 (**₹0** extra to `INF_REELS`). Non-influencer spend scales **1.90×** (`₹3.18L → ₹6.03L/mo`), so expected 30d paid users use **+50% CAC (cautious)** to **+20% CAC (optimistic)**: **964 – 1,229** (blended CAC **₹244.07 – ₹311.32**). Referral is raised in steps starting at **+₹10k** (~₹21k → ~₹31k/mo).
- **Decision triggers & blind spots:** Early check **15 Jan 2027** (signups 1–7 Jan, 7d window): cut any scaled campaign if 7d CAC > **₹450** (referral > **₹200**) or if v6.2 low-RAM success is still < **70%**. Full review **7 Feb 2027** (30d window for 1–7 Jan signups): shift spend out of any campaign with 30d CAC > **₹260** (net revenue per ₹1 < **₹1.50**); scale `TEST_BUDGET` winners only at 30d CAC ≤ **₹230**. Blind spots: no repeat purchases/renewals, no LTV beyond 90 days, no organic lift/cannibalization measurement.

## Key findings so far (Q3 Paywall Test — `paywall_clean` main, `paywall_first_assignment` sensitivity)
- **Split & balance (`[Q3.1]`, `[Q3.1b]`):** Main view `paywall_clean` = **5,950 users** (`2,976` A / `2,974` B; **49.98% B**; SRM z = −0.026, p = 0.979). Balanced across RAM tier (47.4–51.2% B), channel (47.2–50.8% B), assignment week (49.2–51.5% B), and app version (all `6.1`). 100% of users have ≥38 days observed (full 30d window). 0 users paid before assignment. (`v6.2` payments inside 30d: 11 A / 21 B — tiny.)
- **B vs A (main, 30-day window, `[Q3.2]`–`[Q3.3]`):**
  - Conversion: **37.63% vs 29.50%** = **+8.12 pp** (95% CI: **+5.73 to +10.51 pp**, z = +6.66).
  - Net rev/assigned user (non-payers = ₹0): **₹111.33 vs ₹141.54** = **−₹30.21** (95% CI: **−₹43.24 to −₹17.18**, z = −4.54; **−21.3%** upfront!).
  - 7-day matches: conv **+7.45 pp** (+5.12 to +9.78), net rev/user **−₹27.44** (−₹40.04 to −₹14.84).
  - Sensitivity (`paywall_first_assignment`, n=6,020): virtually identical (30d conv **+8.00 pp**, 30d net rev **−₹30.82**).
- **Why revenue fell:** Plan mix shifted heavily from 12-month (`₹799`) to 1-month (`₹149`): **56.4% → 25.5%** 12m share (`−30.9 pp`). Overall refund rate dipped (`5.58% → 4.74%`) **because** 12m passes refund at nearly 2× the rate of 1m passes (**7.31% vs 3.70%**, `[Q3.5b]`), not because B was cleaner within plans.
- **Exploratory subgroups (`[Q3.4]`):** **Same direction in all 8 subgroups** (5 channels × 3 RAM tiers) — higher conversion (+3.8 to +16.3 pp) and lower upfront net rev/user (−₹20.54 to −₹41.57).
- **12-month renewal break-even (manual, non-auto-renewing passes):** To tie A's ₹141.54, B's 1-month buyers must average **2.40 total paid months** (**1.40 repeat renewals** in months 2–12), or **58.4%/month** constant retention (**57.3%/month** if renewals have 0% refunds; alternatively **14.6%** upgrading once to a 12m pass). Assumptions: same refund rate per plan, no discounting, no post-day-30 first-time buyers.
- **Decision:** **Keep A** (do **not** ship B to everyone Monday). High confidence on upfront loss (−₹30.21/user, p < 0.0001); uncertain on 12m total without renewal data. **Renewal data for early 1-month buyers (`Oct 12–Nov 1`, expiring `Nov 11–Dec 1`) should be pulled now**; also consider testing a **Variant C** (12m first + 1m downsell on paywall exit).

## Assumptions
- **File location:** PDF and CSVs sit directly in `d:\assignment_data\` (not `data/`); `analysis.sql` reads them via relative paths from project root.
- **Pre-export payers:** Cannot verify `is_internal` for `user_id < 500000` (absent from `users.csv`); treated as external real payers and kept flagged via `in_users_table = FALSE` in `payments_clean`.
- **Paywall duplicates (70 cross-overs):** **Main analysis (`paywall_clean`)** excludes all 70 users so nobody is contaminated by seeing both variants (5,950 users). **Sensitivity (`paywall_first_assignment`)** keeps their first assignment only (6,020 users, ITT). Q3 will report both.
- **`M_BUYER` Oct 13–15 spend:** Assumed recorded in paise (÷100) because CPM, CPC, and CPI are all ~100× surrounding days while impressions/clicks/installs are normal. (Alternative: drop or impute 3-day median.)
- **Timezones & definitions (per PDF):** `payments.created_at_utc` is UTC; all other timestamps are IST. Paid user = `success` or `refunded`. Net revenue = `success`. Week = Monday–Sunday IST.

## AI usage
- **Tools used:** Google Antigravity (Gemini) for scaffolding, DuckDB SQL drafting, Python automation (`run.py`, `build_dashboard.py`, `build_pdfs.py`), and formatting.
- **What AI built:** Extracted the PDF checklist; wrote SQL data audit, clean views, Q1–Q3 queries, and CSV exports; generated `dashboard.xlsx`, 6-slide `presentation.pdf`, and 1-page `notes.pdf`.
- **AI review & corrections:** An AI reviewed intermediate outputs and flagged concrete issues fixed before finalizing: aligning all 4 dashboard KPI cards to the same `Nov 23–29` 7d cohort, switching Q1.8 recovery to full 7d signup cohorts (reconciling the 28 mid-week upgraders), adding the Shapley average + range, moving Q2 review dates to `15 Jan / 7 Feb 2027` with +20% to +50% CAC and step-1 `+₹10k` referral, turning off Excel line smoothing and fixing `74.2` labels, and framing the v6.2 memory/crash idea strictly as a hypothesis.
- **Verification:** Re-ran `python run.py` from a fresh in-memory DuckDB database and visually inspected every rendered Excel/PDF page.

## With more time
- Check `is_internal` status for pre-export payers (`user_id < 500000`) from the full user database.
- Confirm with finance/ad-ops whether `M_BUYER` Oct 13–15 spend was indeed paise vs rupees (raw invoices).
- Investigate why 70 users were reassigned to the opposite paywall variant (cache/login reset bug?).
- Investigate why `INF_REELS` over-claims installs at 1.46× vs 1.14–1.15× on other channels.
