-- Database: DuckDB
-- Animall Data Analyst Assignment (fictional data) — Submission SQL
-- Runs top to bottom from a fresh database with relative CSV paths (project root).
-- Definitions: paid user = success or refunded; net revenue = success only; week = Mon-Sun IST.
-- Timezones: payments.created_at_utc is UTC (+05:30 -> IST); all other timestamps are IST.

-- =============================================================================
-- 1. LOAD RAW CSVs (kept untouched; app_version loaded as VARCHAR)
-- =============================================================================

CREATE OR REPLACE TABLE raw_users AS
SELECT * FROM read_csv_auto('users.csv', header = true);

CREATE OR REPLACE TABLE raw_events AS
SELECT * FROM read_csv_auto('events.csv', header = true, types = {'app_version': 'VARCHAR'});

CREATE OR REPLACE TABLE raw_payments AS
SELECT * FROM read_csv_auto('payments.csv', header = true, types = {'app_version': 'VARCHAR'});

CREATE OR REPLACE TABLE raw_paywall_test AS
SELECT * FROM read_csv_auto('paywall_test.csv', header = true);

CREATE OR REPLACE TABLE raw_marketing_spend AS
SELECT * FROM read_csv_auto('marketing_spend.csv', header = true);


-- =============================================================================
-- 2. CLEAN VIEWS (single source of truth for all queries below)
-- =============================================================================

-- Remove internal/test accounts and standardize state spellings (blanks -> Unknown).
CREATE OR REPLACE VIEW users_clean AS
SELECT
    user_id,
    signup_at,
    CASE
        WHEN state IS NULL OR TRIM(state) = '' THEN 'Unknown'
        WHEN LOWER(TRIM(state)) IN ('up', 'uttar pradesh') THEN 'Uttar Pradesh'
        WHEN LOWER(TRIM(state)) IN ('mp', 'madhya pradesh') THEN 'Madhya Pradesh'
        ELSE TRIM(state)
    END AS state,
    device_ram_tier,
    acquisition_channel,
    campaign_id
FROM raw_users
WHERE is_internal = 0;

-- Remove exact duplicate event_id rows and internal accounts.
CREATE OR REPLACE VIEW events_clean AS
WITH dedup_events AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY event_id ORDER BY event_ts, user_id) AS rn
    FROM raw_events
)
SELECT e.event_id, e.user_id, e.event_ts, e.event_name, e.app_version
FROM dedup_events e
JOIN users_clean u ON e.user_id = u.user_id
WHERE e.rn = 1;

-- Convert UTC->IST, keep earliest row per gateway_txn_id, remove internal users.
-- Pre-export payers (not in users.csv) stay flagged via in_users_table = FALSE.
CREATE OR REPLACE VIEW payments_clean AS
WITH dedup_payments AS (
    SELECT
        payment_id, gateway_txn_id, user_id, created_at_utc,
        created_at_utc + INTERVAL '5 hours 30 minutes' AS created_at_ist,
        plan, amount_inr, status, app_version,
        ROW_NUMBER() OVER (PARTITION BY gateway_txn_id ORDER BY created_at_utc ASC, payment_id ASC) AS rn
    FROM raw_payments
)
SELECT
    p.payment_id, p.gateway_txn_id, p.user_id, p.created_at_utc, p.created_at_ist,
    p.plan, p.amount_inr, p.status, p.app_version,
    (u.user_id IS NOT NULL) AS in_users_table
FROM dedup_payments p
LEFT JOIN raw_users u ON p.user_id = u.user_id
WHERE p.rn = 1
  AND COALESCE(u.is_internal, 0) = 0;

-- Main paywall view: remove internal users AND all 70 cross-over users (seen in both A & B).
CREATE OR REPLACE VIEW paywall_clean AS
WITH dup_users AS (
    SELECT user_id FROM raw_paywall_test GROUP BY user_id HAVING COUNT(*) > 1
)
SELECT t.user_id, t.variant, t.assigned_at
FROM raw_paywall_test t
JOIN users_clean u ON t.user_id = u.user_id
WHERE t.user_id NOT IN (SELECT user_id FROM dup_users);

-- Sensitivity paywall view: remove internal users, keep first assignment only for the 70 repeats.
CREATE OR REPLACE VIEW paywall_first_assignment AS
WITH ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY assigned_at ASC, variant ASC) AS rn
    FROM raw_paywall_test
)
SELECT r.user_id, r.variant, r.assigned_at
FROM ranked r
JOIN users_clean u ON r.user_id = u.user_id
WHERE r.rn = 1;

-- Fix M_BUYER Oct 13-15 spend recorded in paise (divide by 100).
CREATE OR REPLACE VIEW marketing_clean AS
SELECT
    date, channel, campaign_id,
    CASE
        WHEN campaign_id = 'M_BUYER' AND date BETWEEN DATE '2026-10-13' AND DATE '2026-10-15'
            THEN ROUND(spend_inr / 100.0, 2)
        ELSE spend_inr
    END AS spend_inr,
    spend_inr AS raw_spend_inr,
    impressions, clicks, platform_installs
FROM raw_marketing_spend;

-- Shared user-level conversion & 7-day funnel helper (export cutoff = 2026-12-10 00:00:00 IST).
CREATE OR REPLACE VIEW user_conversion_base AS
WITH pay_flags AS (
    SELECT
        u.user_id,
        MIN(p.created_at_ist) FILTER (WHERE p.status IN ('success', 'refunded')) AS first_paid_at,
        MIN(p.created_at_ist) AS first_attempt_at,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'), 0) AS net_rev_7d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '30 days'), 0) AS net_rev_30d,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS paid_30d
    FROM users_clean u
    LEFT JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table
    GROUP BY u.user_id
),
ev_7d AS (
    SELECT
        u.user_id,
        MAX(CASE WHEN e.event_name = 'view_listing'   AND e.event_ts <= u.signup_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS vl_7d,
        MAX(CASE WHEN e.event_name = 'contact_seller' AND e.event_ts <= u.signup_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS cs_7d,
        MAX(CASE WHEN e.event_name = 'paywall_view'   AND e.event_ts <= u.signup_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS pv_7d,
        MAX(CASE WHEN e.event_name = 'payment_start'  AND e.event_ts <= u.signup_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS ps_7d
    FROM users_clean u
    LEFT JOIN events_clean e ON u.user_id = e.user_id
    GROUP BY u.user_id
)
SELECT
    u.user_id, u.signup_at,
    DATE_TRUNC('week', u.signup_at)::DATE AS signup_week,
    u.state, u.device_ram_tier, u.acquisition_channel,
    COALESCE(u.campaign_id, 'organic') AS campaign_id,
    EPOCH(TIMESTAMP '2026-12-10 00:00:00' - u.signup_at) / 86400.0 AS obs_days,
    pf.first_paid_at,
    CASE WHEN pf.first_paid_at IS NOT NULL THEN 1 ELSE 0 END AS paid_ever,
    CASE WHEN pf.first_paid_at <= u.signup_at + INTERVAL '7 days'  THEN 1 ELSE 0 END AS paid_7d,
    pf.paid_30d, pf.net_rev_7d, pf.net_rev_30d,
    CASE WHEN pf.first_attempt_at <= u.signup_at + INTERVAL '7 days' THEN 1 ELSE 0 END AS attempt_7d,
    ev.vl_7d, ev.cs_7d, ev.pv_7d, ev.ps_7d
FROM users_clean u
LEFT JOIN pay_flags pf ON u.user_id = pf.user_id
LEFT JOIN ev_7d ev ON u.user_id = ev.user_id;

-- Shared paywall outcome helper (main: 5,950 users; sensitivity: 6,020 users).
CREATE OR REPLACE VIEW paywall_outcomes_main AS
WITH agg AS (
    SELECT
        t.user_id, t.variant, t.assigned_at,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS paid_7d,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS paid_30d,
        MAX(CASE WHEN p.status = 'refunded' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS refunded_7d,
        MAX(CASE WHEN p.status = 'refunded' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS refunded_30d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '7 days'), 0) AS net_rev_7d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days'), 0) AS net_rev_30d,
        MIN(p.plan) FILTER (WHERE p.status IN ('success', 'refunded') AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days') AS plan_30d
    FROM paywall_clean t
    LEFT JOIN payments_clean p ON t.user_id = p.user_id AND p.in_users_table
    GROUP BY t.user_id, t.variant, t.assigned_at
)
SELECT a.*, u.device_ram_tier, u.acquisition_channel,
       EPOCH(TIMESTAMP '2026-12-10 00:00:00' - a.assigned_at) / 86400.0 AS obs_days
FROM agg a
JOIN users_clean u ON a.user_id = u.user_id;

CREATE OR REPLACE VIEW paywall_outcomes_sens AS
WITH agg AS (
    SELECT
        t.user_id, t.variant, t.assigned_at,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS paid_30d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days'), 0) AS net_rev_30d
    FROM paywall_first_assignment t
    LEFT JOIN payments_clean p ON t.user_id = p.user_id AND p.in_users_table
    GROUP BY t.user_id, t.variant, t.assigned_at
)
SELECT a.* FROM agg a;


-- =============================================================================
-- Q4. DATA AUDIT EFFECTS
-- =============================================================================

-- [Q4.1] Counts of every data issue found across the 5 raw CSVs
WITH paywall_ranked AS (
    SELECT
        user_id, assigned_at,
        COUNT(*) OVER (PARTITION BY user_id) AS rows_for_user,
        COUNT(DISTINCT variant) OVER (PARTITION BY user_id) AS variants_for_user,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY assigned_at ASC, variant ASC) AS rn
    FROM raw_paywall_test
)
SELECT 'internal_users_removed' AS check_name, COUNT(*) AS count_val FROM raw_users WHERE is_internal = 1
UNION ALL SELECT 'state_spellings_and_blanks', COUNT(*) FROM raw_users WHERE state IS NULL OR state IN ('UP', 'uttar pradesh', 'MP')
UNION ALL SELECT 'duplicate_event_ids_removed', COUNT(*) - COUNT(DISTINCT event_id) FROM raw_events
UNION ALL SELECT 'duplicate_gateway_txn_ids_removed', COUNT(*) - COUNT(DISTINCT gateway_txn_id) FROM raw_payments
UNION ALL SELECT 'pre_export_payment_rows_flagged', COUNT(*) FROM raw_payments p LEFT JOIN raw_users u ON p.user_id = u.user_id WHERE u.user_id IS NULL
UNION ALL SELECT 'payments_pre_signup_if_utc_ignored', COUNT(*) FROM raw_payments p JOIN raw_users u ON p.user_id = u.user_id WHERE p.created_at_utc < u.signup_at
UNION ALL SELECT 'payments_pre_signup_after_ist_fix', COUNT(*) FROM raw_payments p JOIN raw_users u ON p.user_id = u.user_id WHERE (p.created_at_utc + INTERVAL '5 hours 30 minutes') < u.signup_at
UNION ALL SELECT 'paywall_users_in_both_variants', COUNT(*) FROM paywall_ranked WHERE rn = 1 AND rows_for_user = 2 AND variants_for_user = 2
UNION ALL SELECT 'paywall_post_nov1_rows_all_second', COUNT(*) FROM paywall_ranked WHERE assigned_at >= TIMESTAMP '2026-11-02' AND rn = 2
UNION ALL SELECT 'users_clean_rows', COUNT(*) FROM users_clean
UNION ALL SELECT 'events_clean_rows', COUNT(*) FROM events_clean
UNION ALL SELECT 'payments_clean_external_rows', COUNT(*) FROM payments_clean
UNION ALL SELECT 'paywall_clean_main_rows', COUNT(*) FROM paywall_clean
UNION ALL SELECT 'paywall_first_assignment_sens_rows', COUNT(*) FROM paywall_first_assignment;

-- [Q4.2] Before vs after cleaning impact (paid users, conversion %, net revenue)
WITH dedup_pay AS (
    SELECT * FROM (
        SELECT *, ROW_NUMBER() OVER (PARTITION BY gateway_txn_id ORDER BY created_at_utc ASC, payment_id ASC) AS rn
        FROM raw_payments
    ) WHERE rn = 1
),
steps AS (
    SELECT '0. Raw (matched to raw_users)' AS step,
           (SELECT COUNT(*) FROM raw_users) AS signups,
           (SELECT COUNT(DISTINCT p.user_id) FROM raw_payments p JOIN raw_users u ON p.user_id = u.user_id WHERE p.status IN ('success', 'refunded')) AS cohort_paid,
           (SELECT SUM(p.amount_inr) FROM raw_payments p JOIN raw_users u ON p.user_id = u.user_id WHERE p.status = 'success') AS cohort_net_rev,
           (SELECT SUM(amount_inr) FROM raw_payments WHERE status = 'success') AS all_net_rev
    UNION ALL
    SELECT '1. + Deduplicate gateway_txn_id',
           (SELECT COUNT(*) FROM raw_users),
           (SELECT COUNT(DISTINCT p.user_id) FROM dedup_pay p JOIN raw_users u ON p.user_id = u.user_id WHERE p.status IN ('success', 'refunded')),
           (SELECT SUM(p.amount_inr) FROM dedup_pay p JOIN raw_users u ON p.user_id = u.user_id WHERE p.status = 'success'),
           (SELECT SUM(amount_inr) FROM dedup_pay WHERE status = 'success')
    UNION ALL
    SELECT '2. + Exclude is_internal = 1 (CLEAN)',
           (SELECT COUNT(*) FROM users_clean),
           (SELECT COUNT(DISTINCT user_id) FROM payments_clean WHERE in_users_table AND status IN ('success', 'refunded')),
           (SELECT SUM(amount_inr) FROM payments_clean WHERE in_users_table AND status = 'success'),
           (SELECT SUM(amount_inr) FROM payments_clean WHERE status = 'success')
    UNION ALL
    SELECT 'Naive trap (all raw payers / raw signups)',
           (SELECT COUNT(*) FROM raw_users),
           (SELECT COUNT(DISTINCT user_id) FROM raw_payments WHERE status IN ('success', 'refunded')),
           (SELECT SUM(amount_inr) FROM raw_payments WHERE status = 'success'),
           (SELECT SUM(amount_inr) FROM raw_payments WHERE status = 'success')
)
SELECT step, signups, cohort_paid, ROUND(100.0 * cohort_paid / signups, 2) AS cohort_conv_pct, cohort_net_rev, all_net_rev
FROM steps;

-- [Q4.3] Marketing spend fix (M_BUYER Oct 13-15 paise bug) & platform install over-claim ratio (Sep 10-Dec 9)
SELECT
    'spend_before_inr' AS metric, CAST(ROUND(SUM(raw_spend_inr), 2) AS DECIMAL(14, 2)) AS value FROM marketing_clean
UNION ALL
SELECT 'spend_after_inr', CAST(ROUND(SUM(spend_inr), 2) AS DECIMAL(14, 2)) FROM marketing_clean
UNION ALL
SELECT 'spend_removed_inr', CAST(ROUND(SUM(raw_spend_inr - spend_inr), 2) AS DECIMAL(14, 2)) FROM marketing_clean;

-- [Q4.4] Platform-claimed installs vs actual non-internal signups (matching dates Sep 10 - Dec 9)
WITH actual AS (
    SELECT campaign_id, COUNT(*) AS signups
    FROM users_clean WHERE campaign_id IS NOT NULL GROUP BY campaign_id
)
SELECT
    m.channel, m.campaign_id,
    SUM(m.platform_installs) AS platform_installs,
    a.signups AS actual_signups,
    ROUND(SUM(m.platform_installs) * 1.0 / a.signups, 2) AS platform_to_actual_ratio
FROM marketing_clean m
JOIN actual a ON m.campaign_id = a.campaign_id
WHERE m.date >= DATE '2026-09-10'
GROUP BY m.channel, m.campaign_id, a.signups
ORDER BY m.channel, m.campaign_id;


-- =============================================================================
-- Q1. CONVERSION
-- =============================================================================

-- [Q1.1] Product chart (raw, success-only, paid ever) vs clean paid ever vs clean 7-day conversion
WITH raw_s AS (
    SELECT DISTINCT user_id FROM raw_payments WHERE status = 'success'
),
raw_wk AS (
    SELECT DATE_TRUNC('week', u.signup_at)::DATE AS signup_week,
           ROUND(100.0 * COUNT(r.user_id) / COUNT(*), 1) AS hop_pdf_pct
    FROM raw_users u LEFT JOIN raw_s r ON u.user_id = r.user_id
    GROUP BY 1
)
SELECT
    c.signup_week,
    COUNT(*) AS signups,
    r.hop_pdf_pct,
    ROUND(100.0 * AVG(c.paid_ever), 2) AS clean_paid_ever_pct,
    CASE WHEN COUNT(*) FILTER (WHERE c.obs_days >= 7) = COUNT(*) AND c.signup_week >= DATE '2026-09-14'
         THEN ROUND(100.0 * AVG(c.paid_7d), 2) ELSE NULL END AS clean_7d_pct
FROM user_conversion_base c
JOIN raw_wk r ON c.signup_week = r.signup_week
GROUP BY c.signup_week, r.hop_pdf_pct
ORDER BY c.signup_week;

-- [Q1.2] Share of eventual payers paying within 1, 3, 7, 14, and 30 days (users aged >= 30 days)
WITH mature_30d AS (
    SELECT EPOCH(first_paid_at - signup_at) / 86400.0 AS days_to_pay
    FROM user_conversion_base WHERE obs_days >= 30
)
SELECT
    w.window_days,
    COUNT(*) FILTER (WHERE m.days_to_pay <= w.window_days) AS paid_within_window,
    ROUND(100.0 * COUNT(*) FILTER (WHERE m.days_to_pay <= w.window_days)
          / (SELECT COUNT(*) FROM mature_30d WHERE days_to_pay IS NOT NULL), 2) AS share_of_eventual_pct
FROM mature_30d m
CROSS JOIN (VALUES (1), (3), (7), (14), (30)) w(window_days)
GROUP BY w.window_days
ORDER BY w.window_days;

-- [Q1.3] Baseline (Sep 14-Oct 11) vs Paywall Test (Oct 12-25) vs Recent (Nov 9-29), with 95% range
WITH p AS (
    SELECT
        COUNT(*) FILTER (WHERE signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12') AS nb,
        SUM(paid_7d) FILTER (WHERE signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12') AS xb,
        COUNT(*) FILTER (WHERE signup_at >= TIMESTAMP '2026-10-12' AND signup_at < TIMESTAMP '2026-10-26') AS no,
        SUM(paid_7d) FILTER (WHERE signup_at >= TIMESTAMP '2026-10-12' AND signup_at < TIMESTAMP '2026-10-26') AS xo,
        COUNT(*) FILTER (WHERE signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30') AS nr,
        SUM(paid_7d) FILTER (WHERE signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30') AS xr
    FROM user_conversion_base
),
calc AS (
    SELECT 'Baseline -> Recent' AS comparison, nb AS n1, xb * 1.0 / nb AS p1, nr AS n2, xr * 1.0 / nr AS p2 FROM p
    UNION ALL
    SELECT 'Baseline -> Oct 12-25 (test lift)', nb, xb * 1.0 / nb, no, xo * 1.0 / no FROM p
)
SELECT
    comparison,
    ROUND(100.0 * p1, 2) AS rate_1_pct,
    ROUND(100.0 * p2, 2) AS rate_2_pct,
    ROUND(100.0 * (p2 - p1), 2) AS diff_pp,
    ROUND(100.0 * (p2 - p1 - 1.96 * SQRT(p1 * (1 - p1) / n1 + p2 * (1 - p2) / n2)), 2) AS ci95_low_pp,
    ROUND(100.0 * (p2 - p1 + 1.96 * SQRT(p1 * (1 - p1) / n1 + p2 * (1 - p2) / n2)), 2) AS ci95_high_pp
FROM calc;

-- [Q1.4] Conversion drop breakdown: Order A, Order B, and average of both orders
WITH seg AS (
    SELECT
        CASE WHEN signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12' THEN 'base'
             WHEN signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30' THEN 'rec' END AS period,
        acquisition_channel AS ch, device_ram_tier AS ram, paid_7d
    FROM user_conversion_base
    WHERE (signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12')
       OR (signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30')
),
agg AS (
    SELECT ch, ram,
           COUNT(*) FILTER (WHERE period = 'base') AS nb, AVG(paid_7d) FILTER (WHERE period = 'base') AS rb,
           COUNT(*) FILTER (WHERE period = 'rec')  AS nr, AVG(paid_7d) FILTER (WHERE period = 'rec')  AS rr
    FROM seg GROUP BY ch, ram
),
sh AS (
    SELECT ch, ram, nb * 1.0 / SUM(nb) OVER () AS wb, nr * 1.0 / SUM(nr) OVER () AS wr, rb, rr FROM agg
),
orders AS (
    SELECT
        SUM(wb * rb) AS base_r, SUM(wr * rr) AS rec_r,
        SUM((wr - wb) * rb) AS mix_a,
        SUM(wr * (rr - rb)) FILTER (WHERE ram = 'low') AS low_a,
        SUM(wr * (rr - rb)) FILTER (WHERE ram IN ('mid', 'high')) AS mh_a,
        SUM((wr - wb) * rr) AS mix_b,
        SUM(wb * (rr - rb)) FILTER (WHERE ram = 'low') AS low_b,
        SUM(wb * (rr - rb)) FILTER (WHERE ram IN ('mid', 'high')) AS mh_b
    FROM sh
)
SELECT 'Order A (mix first)' AS method,
       ROUND(100.0 * base_r, 2) AS base_pct, ROUND(100.0 * rec_r, 2) AS rec_pct,
       ROUND(100.0 * (rec_r - base_r), 2) AS total_pp,
       ROUND(100.0 * mix_a, 2) AS mix_pp, ROUND(100.0 * low_a, 2) AS low_ram_pp, ROUND(100.0 * mh_a, 2) AS other_pp
FROM orders
UNION ALL
SELECT 'Order B (rate first)', ROUND(100.0 * base_r, 2), ROUND(100.0 * rec_r, 2), ROUND(100.0 * (rec_r - base_r), 2),
       ROUND(100.0 * mix_b, 2), ROUND(100.0 * low_b, 2), ROUND(100.0 * mh_b, 2)
FROM orders
UNION ALL
SELECT 'Average of A and B (headline)', ROUND(100.0 * base_r, 2), ROUND(100.0 * rec_r, 2), ROUND(100.0 * (rec_r - base_r), 2),
       ROUND(100.0 * (mix_a + mix_b) / 2.0, 2), ROUND(100.0 * (low_a + low_b) / 2.0, 2), ROUND(100.0 * (mh_a + mh_b) / 2.0, 2)
FROM orders;

-- [Q1.5] Weekly signups and 7-day paid users: influencer vs non-influencer (baseline vs recent)
WITH base AS (
    SELECT
        CASE WHEN signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12' THEN 'Baseline (Sep 14-Oct 11)'
             WHEN signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30' THEN 'Recent (Nov 9-Nov 29)' END AS period,
        CASE WHEN signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12' THEN 4.0 ELSE 3.0 END AS wks,
        CASE WHEN acquisition_channel = 'influencer' THEN 'influencer' ELSE 'non_influencer' END AS channel_group,
        paid_7d
    FROM user_conversion_base
    WHERE (signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12')
       OR (signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30')
)
SELECT period, channel_group,
       ROUND(COUNT(*) / MAX(wks), 1) AS signups_per_wk,
       ROUND(SUM(paid_7d) / MAX(wks), 1) AS paid_7d_per_wk,
       ROUND(100.0 * AVG(paid_7d), 2) AS conv_7d_pct
FROM base GROUP BY period, channel_group ORDER BY period, channel_group;

-- [Q1.6] Payment attempt success rate: app 6.1 vs 6.2 by RAM tier (same dates: Nov 9 - Dec 9 IST)
SELECT
    u.device_ram_tier,
    ROUND(100.0 * COUNT(*) FILTER (WHERE p.app_version = '6.1' AND p.status IN ('success', 'refunded'))
          / NULLIF(COUNT(*) FILTER (WHERE p.app_version = '6.1'), 0), 1) AS v61_success_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE p.app_version = '6.2' AND p.status IN ('success', 'refunded'))
          / NULLIF(COUNT(*) FILTER (WHERE p.app_version = '6.2'), 0), 1) AS v62_success_pct,
    COUNT(*) FILTER (WHERE p.app_version = '6.1') AS v61_attempts,
    COUNT(*) FILTER (WHERE p.app_version = '6.2') AS v62_attempts
FROM payments_clean p
JOIN users_clean u ON p.user_id = u.user_id
WHERE p.in_users_table AND p.created_at_ist >= TIMESTAMP '2026-11-09'
GROUP BY u.device_ram_tier
ORDER BY CASE u.device_ram_tier WHEN 'low' THEN 1 WHEN 'mid' THEN 2 ELSE 3 END;

-- [Q1.7] Estimated weekly recovery if app 6.2 low-RAM returns to app 6.1 rate (7d cohort + all-age reconciliation)
WITH cohort_7d_attempts AS (
    SELECT u.user_id, DATE_TRUNC('week', u.signup_at)::DATE AS signup_wk,
           MIN(p.app_version) AS app_version,
           MAX(CASE WHEN p.status IN ('success', 'refunded') THEN 1 ELSE 0 END) AS paid_7d
    FROM users_clean u
    JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'
    WHERE u.device_ram_tier = 'low' AND u.signup_at >= TIMESTAMP '2026-11-09'
      AND u.signup_at + INTERVAL '7 days' <= TIMESTAMP '2026-12-10'
    GROUP BY 1, 2
),
v61_7d AS (SELECT AVG(paid_7d) AS r61 FROM cohort_7d_attempts WHERE app_version = '6.1'),
v62_7d AS (
    SELECT COUNT(*) / 2.0 AS u_wk, SUM(paid_7d) / 2.0 AS p_wk, AVG(paid_7d) AS r62
    FROM cohort_7d_attempts WHERE app_version = '6.2' AND signup_wk IN (DATE '2026-11-16', DATE '2026-11-23')
),
pay_wk AS (
    SELECT DATE_TRUNC('week', p.created_at_ist)::DATE AS wk, p.user_id,
           MIN(p.app_version) AS app_version,
           MAX(CASE WHEN p.status IN ('success', 'refunded') THEN 1 ELSE 0 END) AS paid
    FROM payments_clean p JOIN users_clean u ON p.user_id = u.user_id
    WHERE p.in_users_table AND u.device_ram_tier = 'low'
      AND p.created_at_ist >= TIMESTAMP '2026-11-23' AND p.created_at_ist < TIMESTAMP '2026-12-07'
    GROUP BY 1, 2
),
v61_all AS (
    SELECT AVG(paid) AS r61 FROM (
        SELECT p.user_id, MAX(CASE WHEN p.status IN ('success', 'refunded') THEN 1 ELSE 0 END) AS paid
        FROM payments_clean p JOIN users_clean u ON p.user_id = u.user_id
        WHERE p.in_users_table AND u.device_ram_tier = 'low' AND p.app_version = '6.1'
          AND p.created_at_ist >= TIMESTAMP '2026-11-09'
        GROUP BY p.user_id
    )
),
rev AS (
    SELECT SUM(amount_inr) FILTER (WHERE status = 'success') * 1.0
           / COUNT(DISTINCT user_id) FILTER (WHERE status IN ('success', 'refunded')) AS nrpu
    FROM payments_clean WHERE in_users_table
)
SELECT '7d cohort (Nov 16-29, 2 full wks)' AS basis,
       ROUND(v62_7d.u_wk, 1) AS attempt_users_per_wk,
       ROUND(100.0 * v62_7d.r62, 2) AS v62_pct, ROUND(100.0 * v61_7d.r61, 2) AS v61_pct,
       ROUND(v62_7d.u_wk * (v61_7d.r61 - v62_7d.r62), 1) AS recovered_paid_per_wk,
       ROUND(v62_7d.u_wk * (v61_7d.r61 - v62_7d.r62) * rev.nrpu, 0) AS recovered_net_rev_per_wk
FROM v62_7d, v61_7d, rev
UNION ALL
SELECT 'Payment-week all ages (Nov 23-Dec 6)',
       ROUND(COUNT(*) / 2.0, 1),
       ROUND(100.0 * AVG(paid), 2), ROUND(100.0 * MAX(v61_all.r61), 2),
       ROUND((COUNT(*) / 2.0) * (MAX(v61_all.r61) - AVG(paid)), 1),
       ROUND((COUNT(*) / 2.0) * (MAX(v61_all.r61) - AVG(paid)) * MAX(rev.nrpu), 0)
FROM pay_wk, v61_all, rev WHERE app_version = '6.2';


-- =============================================================================
-- Q2. MARKETING (matching date ranges: CPS Sep 10-Dec 9, 7d Sep 10-Dec 2, 30d Sep 10-Nov 9)
-- =============================================================================

-- [Q2.1] Raw vs clean platform-claimed cost per install (Meta Rs 47 was Oct 13-15 paise bug)
SELECT
    channel,
    ROUND(SUM(raw_spend_inr) / SUM(platform_installs), 2) AS raw_platform_cpi,
    ROUND(SUM(spend_inr) / SUM(platform_installs), 2) AS clean_platform_cpi
FROM marketing_clean
GROUP BY channel
ORDER BY channel;

-- [Q2.2] Per campaign: spend, actual signups, cost per signup, 7d & 30d cost per paid user and net rev per Rs 1
WITH u_agg AS (
    SELECT
        acquisition_channel AS channel, campaign_id,
        COUNT(*) AS signups_all,
        SUM(paid_7d) FILTER (WHERE signup_at < TIMESTAMP '2026-12-03') AS paid_7d,
        SUM(net_rev_7d) FILTER (WHERE signup_at < TIMESTAMP '2026-12-03') AS rev_7d,
        SUM(paid_30d) FILTER (WHERE signup_at < TIMESTAMP '2026-11-10') AS paid_30d,
        SUM(net_rev_30d) FILTER (WHERE signup_at < TIMESTAMP '2026-11-10') AS rev_30d
    FROM user_conversion_base
    GROUP BY 1, 2
),
sp AS (
    SELECT
        campaign_id,
        SUM(spend_inr) FILTER (WHERE date >= DATE '2026-09-10') AS sp_all,
        SUM(spend_inr) FILTER (WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-12-02') AS sp_7d,
        SUM(spend_inr) FILTER (WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-11-09') AS sp_30d
    FROM marketing_clean GROUP BY campaign_id
)
SELECT
    u.channel, u.campaign_id,
    ROUND(s.sp_all, 0) AS spend_91d, u.signups_all, ROUND(s.sp_all / u.signups_all, 2) AS cost_per_signup,
    u.paid_7d, ROUND(s.sp_7d / NULLIF(u.paid_7d, 0), 2) AS cost_per_paid_7d,
    u.paid_30d, ROUND(s.sp_30d / NULLIF(u.paid_30d, 0), 2) AS cost_per_paid_30d,
    ROUND(u.rev_30d / NULLIF(s.sp_30d, 0), 2) AS net_rev_per_rupee_30d
FROM u_agg u LEFT JOIN sp s ON u.campaign_id = s.campaign_id
ORDER BY net_rev_per_rupee_30d DESC NULLS LAST;

-- [Q2.3] Influencer before vs after Oct 28 scale-up (7-day window, matching dates)
WITH ua AS (
    SELECT CASE WHEN signup_at < TIMESTAMP '2026-10-28' THEN '1_pre_scale (Sep 10-Oct 27)'
                ELSE '2_post_scale (Oct 28-Dec 2)' END AS period,
           COUNT(*) AS signups, SUM(paid_7d) AS paid_7d, SUM(net_rev_7d) AS rev_7d
    FROM user_conversion_base
    WHERE campaign_id = 'INF_REELS' AND signup_at < TIMESTAMP '2026-12-03'
    GROUP BY 1
),
sp AS (
    SELECT CASE WHEN date < DATE '2026-10-28' THEN '1_pre_scale (Sep 10-Oct 27)'
                ELSE '2_post_scale (Oct 28-Dec 2)' END AS period,
           COUNT(*) AS days, SUM(spend_inr) AS spend
    FROM marketing_clean
    WHERE campaign_id = 'INF_REELS' AND date BETWEEN DATE '2026-09-10' AND DATE '2026-12-02'
    GROUP BY 1
)
SELECT ua.period, sp.days, ROUND(sp.spend / sp.days, 2) AS spend_per_day,
       ROUND(sp.spend / ua.signups, 2) AS cost_per_signup,
       ua.paid_7d, ROUND(sp.spend / ua.paid_7d, 2) AS cost_per_paid_7d,
       ROUND(ua.rev_7d / sp.spend, 2) AS net_rev_per_rupee_7d
FROM ua JOIN sp ON ua.period = sp.period ORDER BY ua.period;

-- [Q2.4] Proposed extra Rs 3 lakh split (starts 1 Jan 2027; cautious +50%, optimistic +20% cost/paid)
WITH cac_ref AS (
    SELECT u.campaign_id, m.sp_30d / u.p30 AS cac_30d
    FROM (SELECT campaign_id, SUM(paid_30d) AS p30 FROM user_conversion_base WHERE signup_at < TIMESTAMP '2026-11-10' AND campaign_id <> 'organic' GROUP BY 1) u
    JOIN (SELECT campaign_id, SUM(spend_inr) AS sp_30d FROM marketing_clean WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-11-09' GROUP BY 1) m
      ON u.campaign_id = m.campaign_id
),
plan AS (
    SELECT * FROM (VALUES
        ('M_BUYER',     110000.0), ('G_UAC_2', 90000.0), ('G_UAC_1', 50000.0),
        ('M_SELLER',     25000.0), ('TEST_BUDGET', 15000.0), ('REF_IN_APP', 10000.0)
    ) t(campaign_id, extra_budget_inr)
),
rows_out AS (
    SELECT p.campaign_id, CAST(p.extra_budget_inr AS BIGINT) AS extra_budget_inr,
           ROUND(100.0 * p.extra_budget_inr / 300000.0, 1) AS share_pct,
           ROUND(c.cac_30d, 2) AS pre_bug_cac_30d,
           CASE WHEN p.campaign_id = 'TEST_BUDGET' THEN 0 ELSE p.extra_budget_inr / (c.cac_30d * 1.50) END AS p_caut,
           CASE WHEN p.campaign_id = 'TEST_BUDGET'
                THEN p.extra_budget_inr / ((SELECT cac_30d FROM cac_ref WHERE campaign_id = 'INF_REELS') * 1.20)
                ELSE p.extra_budget_inr / (c.cac_30d * 1.20) END AS p_opt
    FROM plan p LEFT JOIN cac_ref c ON p.campaign_id = c.campaign_id
)
SELECT campaign_id, extra_budget_inr, share_pct, pre_bug_cac_30d,
       ROUND(p_caut, 0) AS paid_cautious_plus50, ROUND(p_opt, 0) AS paid_optimistic_plus20
FROM rows_out
UNION ALL
SELECT 'TOTAL', CAST(SUM(extra_budget_inr) AS BIGINT), 100.0, NULL,
       ROUND(SUM(p_caut), 0), ROUND(SUM(p_opt), 0)
FROM rows_out;


-- =============================================================================
-- Q3. PAYWALL TEST (main: 5,950 users; sensitivity: 6,020 users)
-- =============================================================================

-- [Q3.1] 50/50 split check and observation completeness (main)
SELECT COUNT(*) AS total_users,
       COUNT(*) FILTER (WHERE variant = 'A') AS users_a,
       COUNT(*) FILTER (WHERE variant = 'B') AS users_b,
       ROUND(100.0 * COUNT(*) FILTER (WHERE variant = 'B') / COUNT(*), 2) AS pct_b,
       ROUND(MIN(obs_days), 1) AS min_obs_days
FROM paywall_outcomes_main;

-- [Q3.2] 30-day outcomes per assigned user (main) and refund rate by plan
SELECT variant, COUNT(*) AS assigned_users,
       SUM(paid_30d) AS paid_30d, ROUND(100.0 * AVG(paid_30d), 2) AS conv_30d_pct,
       ROUND(AVG(net_rev_30d), 2) AS net_rev_per_user_30d,
       ROUND(100.0 * COUNT(*) FILTER (WHERE plan_30d = '12_month') / SUM(paid_30d), 1) AS pct_12m_30d,
       ROUND(100.0 * SUM(refunded_30d) / SUM(paid_30d), 2) AS refund_pct_30d
FROM paywall_outcomes_main GROUP BY variant ORDER BY variant;

-- [Q3.3] B minus A with 95% likely range (main vs sensitivity)
WITH stats AS (
    SELECT 'MAIN (exclude 70)' AS dataset, '30d_conv_pp' AS metric,
           COUNT(*) FILTER (WHERE variant = 'A') AS na, COUNT(*) FILTER (WHERE variant = 'B') AS nb,
           100.0 * AVG(paid_30d) FILTER (WHERE variant = 'A') AS ma, 100.0 * AVG(paid_30d) FILTER (WHERE variant = 'B') AS mb,
           10000.0 * VAR_SAMP(paid_30d) FILTER (WHERE variant = 'A') AS va, 10000.0 * VAR_SAMP(paid_30d) FILTER (WHERE variant = 'B') AS vb
    FROM paywall_outcomes_main
    UNION ALL
    SELECT 'MAIN (exclude 70)', '30d_net_rev_inr',
           COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
           AVG(net_rev_30d) FILTER (WHERE variant = 'A'), AVG(net_rev_30d) FILTER (WHERE variant = 'B'),
           VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'A'), VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'B')
    FROM paywall_outcomes_main
    UNION ALL
    SELECT 'SENSITIVITY (first row)', '30d_conv_pp',
           COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
           100.0 * AVG(paid_30d) FILTER (WHERE variant = 'A'), 100.0 * AVG(paid_30d) FILTER (WHERE variant = 'B'),
           10000.0 * VAR_SAMP(paid_30d) FILTER (WHERE variant = 'A'), 10000.0 * VAR_SAMP(paid_30d) FILTER (WHERE variant = 'B')
    FROM paywall_outcomes_sens
    UNION ALL
    SELECT 'SENSITIVITY (first row)', '30d_net_rev_inr',
           COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
           AVG(net_rev_30d) FILTER (WHERE variant = 'A'), AVG(net_rev_30d) FILTER (WHERE variant = 'B'),
           VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'A'), VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'B')
    FROM paywall_outcomes_sens
)
SELECT dataset, metric, ROUND(ma, 2) AS arm_a, ROUND(mb, 2) AS arm_b, ROUND(mb - ma, 2) AS b_minus_a,
       ROUND((mb - ma) - 1.96 * SQRT(va / na + vb / nb), 2) AS ci95_low,
       ROUND((mb - ma) + 1.96 * SQRT(va / na + vb / nb), 2) AS ci95_high
FROM stats;

-- [Q3.4] 12-month renewal break-even inputs (net revenue contribution per assigned user by plan)
SELECT variant, plan_30d, COUNT(*) AS paid_users_30d,
       ROUND(100.0 * SUM(refunded_30d) / COUNT(*), 2) AS refund_pct,
       ROUND(SUM(net_rev_30d), 0) AS total_net_rev_30d,
       ROUND(SUM(net_rev_30d) / (SELECT COUNT(*) FROM paywall_outcomes_main m2 WHERE m2.variant = m.variant), 2) AS rev_per_assigned_user
FROM paywall_outcomes_main m WHERE paid_30d = 1
GROUP BY variant, plan_30d ORDER BY variant, plan_30d;


-- =============================================================================
-- DASHBOARD NUMBERS (complete 7-day signup cohorts)
-- =============================================================================

-- [Dashboard KPIs] Nov 23-29 vs Nov 16-22 and Sep 14-Oct 11 weekly average (all 4 cards aligned)
WITH wc AS (
    SELECT signup_week AS wk, COUNT(*) AS signups, SUM(paid_7d) AS paid_7d,
           ROUND(100.0 * AVG(paid_7d), 2) AS conv_7d_pct, SUM(net_rev_7d) AS net_rev_7d
    FROM user_conversion_base
    WHERE obs_days >= 7 AND signup_week BETWEEN DATE '2026-09-14' AND DATE '2026-11-23'
    GROUP BY signup_week
),
ba AS (
    SELECT ROUND(AVG(signups), 0) AS s_b, ROUND(100.0 * SUM(paid_7d) / SUM(signups), 2) AS c_b,
           ROUND(AVG(paid_7d), 0) AS p_b, ROUND(AVG(net_rev_7d), 0) AS r_b
    FROM wc WHERE wk BETWEEN DATE '2026-09-14' AND DATE '2026-10-05'
)
SELECT 'Signups' AS kpi, (SELECT signups FROM wc WHERE wk = DATE '2026-11-23') AS nov23_29,
       (SELECT signups FROM wc WHERE wk = DATE '2026-11-16') AS nov16_22, (SELECT s_b FROM ba) AS baseline_avg
UNION ALL SELECT '7-day Conversion (%)', (SELECT conv_7d_pct FROM wc WHERE wk = DATE '2026-11-23'),
       (SELECT conv_7d_pct FROM wc WHERE wk = DATE '2026-11-16'), (SELECT c_b FROM ba)
UNION ALL SELECT '7-day Paid Users', (SELECT paid_7d FROM wc WHERE wk = DATE '2026-11-23'),
       (SELECT paid_7d FROM wc WHERE wk = DATE '2026-11-16'), (SELECT p_b FROM ba)
UNION ALL SELECT '7-day Net Revenue (INR)', (SELECT net_rev_7d FROM wc WHERE wk = DATE '2026-11-23'),
       (SELECT net_rev_7d FROM wc WHERE wk = DATE '2026-11-16'), (SELECT r_b FROM ba);

-- [Dashboard Weekly] Complete weeks (14 Sep - 23 Nov): conversion, influencer split, and 7-day funnel
SELECT
    signup_week, COUNT(*) AS signups,
    ROUND(100.0 * AVG(paid_7d), 2) AS conv_7d_pct,
    ROUND(100.0 * AVG(paid_7d) FILTER (WHERE acquisition_channel <> 'influencer'), 2) AS non_inf_conv_7d_pct,
    SUM(paid_7d) FILTER (WHERE acquisition_channel <> 'influencer') AS non_inf_paid_7d,
    SUM(paid_7d) FILTER (WHERE acquisition_channel = 'influencer') AS inf_paid_7d,
    ROUND(100.0 * AVG(vl_7d), 1) AS view_pct,
    ROUND(100.0 * AVG(cs_7d), 1) AS contact_pct,
    ROUND(100.0 * AVG(pv_7d), 1) AS paywall_pct,
    ROUND(100.0 * AVG(ps_7d), 1) AS pay_start_pct
FROM user_conversion_base
WHERE signup_week BETWEEN DATE '2026-09-14' AND DATE '2026-11-23'
GROUP BY signup_week ORDER BY signup_week;
