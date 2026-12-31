-- Database: DuckDB
-- Animall Data Analyst Assignment (fictional data)
-- Run from the project root folder (d:\assignment_data) so relative CSV paths resolve cleanly.
-- All main numbers for Questions 1 to 3 are computed in SQL below.
-- Timezone rule from the PDF: payments.created_at_utc is UTC; all other timestamps/dates are IST.

-- =============================================================================
-- SETUP: Load raw CSV files into DuckDB tables (never modified after load)
-- =============================================================================

-- [Setup] Load users.csv (one row per signup during the export period)
CREATE OR REPLACE TABLE raw_users AS
SELECT *
FROM read_csv_auto('users.csv', header = true);

-- [Setup] Load events.csv (app events for users in users.csv; keep app_version as VARCHAR)
CREATE OR REPLACE TABLE raw_events AS
SELECT *
FROM read_csv_auto('events.csv', header = true, types = {'app_version': 'VARCHAR'});

-- [Setup] Load payments.csv (all payment attempts; created_at_utc is UTC; keep app_version as VARCHAR)
CREATE OR REPLACE TABLE raw_payments AS
SELECT *
FROM read_csv_auto('payments.csv', header = true, types = {'app_version': 'VARCHAR'});

-- [Setup] Load paywall_test.csv (A/B test assignment)
CREATE OR REPLACE TABLE raw_paywall_test AS
SELECT *
FROM read_csv_auto('paywall_test.csv', header = true);

-- [Setup] Load marketing_spend.csv (daily campaign spend in IST)
CREATE OR REPLACE TABLE raw_marketing_spend AS
SELECT *
FROM read_csv_auto('marketing_spend.csv', header = true);


-- =============================================================================
-- INITIAL LOAD CHECK: Row counts, column types, and date ranges
-- =============================================================================

-- [Setup Check 1] Row counts for each loaded table
WITH counts AS (
    SELECT 'raw_users' AS table_name, COUNT(*) AS row_count FROM raw_users
    UNION ALL
    SELECT 'raw_events', COUNT(*) FROM raw_events
    UNION ALL
    SELECT 'raw_payments', COUNT(*) FROM raw_payments
    UNION ALL
    SELECT 'raw_paywall_test', COUNT(*) FROM raw_paywall_test
    UNION ALL
    SELECT 'raw_marketing_spend', COUNT(*) FROM raw_marketing_spend
)
SELECT table_name, row_count
FROM counts;

-- [Setup Check 2] Column names and inferred DuckDB data types
SELECT
    table_name,
    ordinal_position AS col_pos,
    column_name,
    data_type
FROM information_schema.columns
WHERE table_name IN (
    'raw_users',
    'raw_events',
    'raw_payments',
    'raw_paywall_test',
    'raw_marketing_spend'
)
ORDER BY table_name, ordinal_position;

-- [Setup Check 3] Date ranges for each table's timestamp/date column
-- Note: payments.created_at_utc is UTC; we also show its IST equivalent (+05:30).
WITH ranges AS (
    SELECT
        'raw_users' AS table_name,
        'signup_at' AS date_column,
        'IST' AS timezone,
        CAST(MIN(signup_at) AS VARCHAR) AS min_value,
        CAST(MAX(signup_at) AS VARCHAR) AS max_value
    FROM raw_users
    UNION ALL
    SELECT
        'raw_events',
        'event_ts',
        'IST',
        CAST(MIN(event_ts) AS VARCHAR),
        CAST(MAX(event_ts) AS VARCHAR)
    FROM raw_events
    UNION ALL
    SELECT
        'raw_payments',
        'created_at_utc',
        'UTC (raw)',
        CAST(MIN(created_at_utc) AS VARCHAR),
        CAST(MAX(created_at_utc) AS VARCHAR)
    FROM raw_payments
    UNION ALL
    SELECT
        'raw_payments',
        'created_at_utc + 05:30',
        'IST (converted)',
        CAST(MIN(created_at_utc + INTERVAL '5 hours 30 minutes') AS VARCHAR),
        CAST(MAX(created_at_utc + INTERVAL '5 hours 30 minutes') AS VARCHAR)
    FROM raw_payments
    UNION ALL
    SELECT
        'raw_paywall_test',
        'assigned_at',
        'IST',
        CAST(MIN(assigned_at) AS VARCHAR),
        CAST(MAX(assigned_at) AS VARCHAR)
    FROM raw_paywall_test
    UNION ALL
    SELECT
        'raw_marketing_spend',
        'date',
        'IST',
        CAST(MIN(date) AS VARCHAR),
        CAST(MAX(date) AS VARCHAR)
    FROM raw_marketing_spend
)
SELECT table_name, date_column, timezone, min_value, max_value
FROM ranges;


-- =============================================================================
-- QUESTION 4: DATA AUDIT (raw tables remain untouched)
-- =============================================================================

-- -----------------------------------------------------------------------------
-- A. USERS AUDIT
-- -----------------------------------------------------------------------------

-- [Q4 Audit U1] Users: duplicate user_id, internal flag, channel vs campaign_id
WITH checks AS (
    SELECT
        COUNT(*) AS total_rows,
        COUNT(*) - COUNT(DISTINCT user_id) AS duplicate_user_ids,
        COUNT(*) FILTER (WHERE is_internal = 1) AS internal_users,
        COUNT(*) FILTER (WHERE acquisition_channel = 'organic' AND campaign_id IS NOT NULL) AS organic_with_campaign,
        COUNT(*) FILTER (WHERE acquisition_channel <> 'organic' AND campaign_id IS NULL) AS paid_missing_campaign,
        COUNT(*) FILTER (WHERE device_ram_tier IS NULL) AS null_ram_tier
    FROM raw_users
)
SELECT * FROM checks;

-- [Q4 Audit U1b] Users: channel and campaign_id combinations (verify mapping)
SELECT
    acquisition_channel,
    COALESCE(campaign_id, '(null)') AS campaign_id,
    COUNT(*) AS user_count
FROM raw_users
GROUP BY 1, 2
ORDER BY 1, 2;

-- [Q4 Audit U1c] Users: 5 example internal accounts (is_internal = 1)
SELECT user_id, signup_at, state, device_ram_tier, acquisition_channel, campaign_id, is_internal
FROM raw_users
WHERE is_internal = 1
ORDER BY user_id
LIMIT 5;

-- [Q4 Audit U2] Users: state spellings and blank/null counts
SELECT
    COALESCE(state, '(blank/null)') AS raw_state,
    COUNT(*) AS row_count
FROM raw_users
GROUP BY 1
ORDER BY 1;

-- [Q4 Audit U2b] Users: 5 example rows with non-standard or blank state
SELECT user_id, signup_at, COALESCE(state, '(blank/null)') AS raw_state, acquisition_channel
FROM raw_users
WHERE state IS NULL OR state IN ('UP', 'uttar pradesh', 'MP')
ORDER BY user_id
LIMIT 5;


-- -----------------------------------------------------------------------------
-- B. EVENTS AUDIT
-- -----------------------------------------------------------------------------

-- [Q4 Audit E1] Events: exact duplicates, repeated event_id, unknown users, pre-signup, internal
WITH distinct_events AS (
    SELECT DISTINCT * FROM raw_events
),
event_id_conflicts AS (
    SELECT event_id
    FROM distinct_events
    GROUP BY event_id
    HAVING COUNT(*) > 1
)
SELECT
    (SELECT COUNT(*) FROM raw_events) AS total_rows,
    (SELECT COUNT(*) FROM raw_events) - (SELECT COUNT(*) FROM distinct_events) AS exact_duplicate_extra_rows,
    (SELECT COUNT(*) FROM raw_events) - (SELECT COUNT(DISTINCT event_id) FROM raw_events) AS repeated_event_id_extra_rows,
    (SELECT COUNT(*) FROM event_id_conflicts) AS event_ids_with_diff_content,
    (SELECT COUNT(*) FROM raw_events e LEFT JOIN raw_users u ON e.user_id = u.user_id WHERE u.user_id IS NULL) AS unknown_user_events,
    (SELECT COUNT(*) FROM raw_events e JOIN raw_users u ON e.user_id = u.user_id WHERE e.event_ts < u.signup_at) AS pre_signup_events,
    (SELECT COUNT(*) FROM raw_events e JOIN raw_users u ON e.user_id = u.user_id WHERE u.is_internal = 1) AS internal_user_events;

-- [Q4 Audit E1b] Events: 5 example duplicate event_id pairs
WITH dup_ids AS (
    SELECT event_id
    FROM raw_events
    GROUP BY event_id
    HAVING COUNT(*) > 1
    ORDER BY event_id
    LIMIT 5
)
SELECT e.event_id, e.user_id, e.event_ts, e.event_name, e.app_version
FROM raw_events e
JOIN dup_ids d ON e.event_id = d.event_id
ORDER BY e.event_id;

-- [Q4 Audit E2] Events: raw app_version strings (check e.g. 6.1 vs 6.10)
SELECT
    app_version AS raw_app_version_text,
    COUNT(*) AS row_count
FROM read_csv('events.csv', all_varchar = true, header = true)
GROUP BY 1
ORDER BY 1;

-- [Q4 Audit E3] Events: active date ranges and zero-day check by app_version and event_name
WITH spans AS (
    SELECT
        app_version,
        MIN(CAST(event_ts AS DATE)) AS min_date,
        MAX(CAST(event_ts AS DATE)) AS max_date
    FROM raw_events
    GROUP BY app_version
),
calendar AS (
    SELECT
        s.app_version,
        CAST(d AS DATE) AS dt,
        ev.event_name
    FROM spans s,
         generate_series(s.min_date, s.max_date, INTERVAL '1 day') t(d),
         (VALUES ('view_listing'), ('contact_seller'), ('paywall_view'), ('payment_start')) ev(event_name)
),
daily_counts AS (
    SELECT
        app_version,
        CAST(event_ts AS DATE) AS dt,
        event_name,
        COUNT(*) AS events
    FROM raw_events
    GROUP BY 1, 2, 3
)
SELECT
    c.app_version,
    c.event_name,
    MIN(c.dt) AS first_date,
    MAX(c.dt) AS last_date,
    COUNT(*) AS expected_days,
    COUNT(d.events) AS active_days,
    COUNT(*) - COUNT(d.events) AS missing_days,
    COALESCE(SUM(d.events), 0) AS total_events
FROM calendar c
LEFT JOIN daily_counts d
    ON c.app_version = d.app_version
   AND c.dt = d.dt
   AND c.event_name = d.event_name
GROUP BY 1, 2
ORDER BY 1, 2;

-- [Q4 Audit E3b] Events: days with >50% day-over-day volume swing within an app_version
WITH daily AS (
    SELECT
        CAST(event_ts AS DATE) AS dt,
        app_version,
        COUNT(*) AS events
    FROM raw_events
    GROUP BY 1, 2
),
with_prev AS (
    SELECT
        dt,
        app_version,
        events,
        LAG(events) OVER (PARTITION BY app_version ORDER BY dt) AS prev_day_events
    FROM daily
)
SELECT
    dt,
    app_version,
    prev_day_events,
    events,
    ROUND(100.0 * (events - prev_day_events) / prev_day_events, 1) AS pct_change
FROM with_prev
WHERE prev_day_events IS NOT NULL
  AND (events > 1.5 * prev_day_events OR events < 0.5 * prev_day_events)
ORDER BY app_version, dt;


-- -----------------------------------------------------------------------------
-- C. PAYMENTS AUDIT
-- -----------------------------------------------------------------------------

-- [Q4 Audit P1] Payments: repeated gateway_txn_id (compare status, time, amount, user, plan, version)
WITH dup_groups AS (
    SELECT
        gateway_txn_id,
        COUNT(*) AS rows_in_group,
        COUNT(DISTINCT status) AS distinct_statuses,
        COUNT(DISTINCT created_at_utc) AS distinct_times,
        COUNT(DISTINCT amount_inr) AS distinct_amounts,
        COUNT(DISTINCT user_id) AS distinct_users,
        COUNT(DISTINCT plan) AS distinct_plans,
        COUNT(DISTINCT app_version) AS distinct_versions,
        STRING_AGG(DISTINCT status, ',' ORDER BY status) AS status_list,
        EPOCH(MAX(created_at_utc) - MIN(created_at_utc)) AS time_diff_sec
    FROM raw_payments
    GROUP BY gateway_txn_id
    HAVING COUNT(*) > 1
)
SELECT
    rows_in_group,
    distinct_statuses,
    distinct_times,
    distinct_amounts,
    distinct_users,
    distinct_plans,
    distinct_versions,
    status_list,
    COUNT(*) AS num_groups,
    MIN(time_diff_sec) AS min_diff_sec,
    MAX(time_diff_sec) AS max_diff_sec,
    ROUND(AVG(time_diff_sec), 1) AS avg_diff_sec
FROM dup_groups
GROUP BY 1, 2, 3, 4, 5, 6, 7, 8
ORDER BY num_groups DESC;

-- [Q4 Audit P1b] Payments: 5 example duplicate gateway_txn_id pairs
WITH sample_txns AS (
    SELECT gateway_txn_id
    FROM raw_payments
    GROUP BY gateway_txn_id
    HAVING COUNT(*) > 1
    ORDER BY gateway_txn_id
    LIMIT 5
)
SELECT
    p.payment_id,
    p.gateway_txn_id,
    p.user_id,
    p.created_at_utc,
    p.plan,
    p.amount_inr,
    p.status,
    p.app_version
FROM raw_payments p
JOIN sample_txns s ON p.gateway_txn_id = s.gateway_txn_id
ORDER BY p.gateway_txn_id, p.created_at_utc, p.payment_id;

-- [Q4 Audit P2] Payments: UTC vs IST conversion check (before-signup count)
SELECT
    COUNT(*) AS matched_user_payments,
    COUNT(*) FILTER (WHERE p.created_at_utc < u.signup_at) AS appears_before_signup_if_utc_ignored,
    COUNT(*) FILTER (WHERE (p.created_at_utc + INTERVAL '5 hours 30 minutes') < u.signup_at) AS before_signup_after_ist_fix
FROM raw_payments p
JOIN raw_users u ON p.user_id = u.user_id;

-- [Q4 Audit P2b] Payments: 5 example rows that look pre-signup without UTC->IST conversion
SELECT
    p.payment_id,
    p.user_id,
    u.signup_at AS signup_at_ist,
    p.created_at_utc,
    p.created_at_utc + INTERVAL '5 hours 30 minutes' AS created_at_ist,
    p.status
FROM raw_payments p
JOIN raw_users u ON p.user_id = u.user_id
WHERE p.created_at_utc < u.signup_at
ORDER BY p.payment_id
LIMIT 5;

-- [Q4 Audit P3] Payments: check plan matches amount_inr (1_month=149, 12_month=799) and status counts
SELECT
    plan,
    amount_inr,
    status,
    COUNT(*) AS row_count,
    CASE
        WHEN (plan = '1_month' AND amount_inr = 149) OR (plan = '12_month' AND amount_inr = 799)
            THEN 'OK'
        ELSE 'MISMATCH'
    END AS price_check
FROM raw_payments
GROUP BY 1, 2, 3
ORDER BY 1, 2, 3;

-- [Q4 Audit P4] Payments: users not in users.csv (confirm pre-export signups) and internal users
WITH payment_flags AS (
    SELECT
        p.payment_id,
        p.user_id,
        p.status,
        p.created_at_utc + INTERVAL '5 hours 30 minutes' AS created_at_ist,
        u.user_id IS NULL AS not_in_users,
        COALESCE(u.is_internal, 0) = 1 AS is_internal
    FROM raw_payments p
    LEFT JOIN raw_users u ON p.user_id = u.user_id
)
SELECT
    'not_in_users_csv' AS segment,
    COUNT(*) AS payment_rows,
    COUNT(DISTINCT user_id) AS distinct_users,
    MIN(user_id) AS min_user_id,
    MAX(user_id) AS max_user_id,
    MIN(CAST(created_at_ist AS DATE)) AS min_date_ist,
    MAX(CAST(created_at_ist AS DATE)) AS max_date_ist,
    (SELECT COUNT(*) FROM raw_events e WHERE e.user_id NOT IN (SELECT user_id FROM raw_users)) AS events_for_segment
FROM payment_flags
WHERE not_in_users
UNION ALL
SELECT
    'in_users_csv (for comparison)',
    COUNT(*),
    COUNT(DISTINCT user_id),
    MIN(user_id),
    MAX(user_id),
    MIN(CAST(created_at_ist AS DATE)),
    MAX(CAST(created_at_ist AS DATE)),
    NULL
FROM payment_flags
WHERE NOT not_in_users AND NOT is_internal
UNION ALL
SELECT
    'internal_users (is_internal=1)',
    COUNT(*),
    COUNT(DISTINCT user_id),
    MIN(user_id),
    MAX(user_id),
    MIN(CAST(created_at_ist AS DATE)),
    MAX(CAST(created_at_ist AS DATE)),
    NULL
FROM payment_flags
WHERE is_internal;

-- [Q4 Audit P4b] Payments: 5 example rows for users not in users.csv
SELECT
    p.payment_id,
    p.gateway_txn_id,
    p.user_id,
    p.created_at_utc + INTERVAL '5 hours 30 minutes' AS created_at_ist,
    p.plan,
    p.amount_inr,
    p.status
FROM raw_payments p
LEFT JOIN raw_users u ON p.user_id = u.user_id
WHERE u.user_id IS NULL
ORDER BY p.payment_id
LIMIT 5;

-- [Q4 Audit P4c] Payments: 5 example rows for internal users (is_internal = 1)
SELECT
    p.payment_id,
    p.gateway_txn_id,
    p.user_id,
    p.created_at_utc + INTERVAL '5 hours 30 minutes' AS created_at_ist,
    p.plan,
    p.amount_inr,
    p.status
FROM raw_payments p
JOIN raw_users u ON p.user_id = u.user_id
WHERE u.is_internal = 1
ORDER BY p.payment_id
LIMIT 5;

-- [Q4 Audit P5] Payments: attempts and success rate by app_version (raw, IST dates)
SELECT
    app_version,
    MIN(CAST(created_at_utc + INTERVAL '5 hours 30 minutes' AS DATE)) AS first_date_ist,
    MAX(CAST(created_at_utc + INTERVAL '5 hours 30 minutes' AS DATE)) AS last_date_ist,
    COUNT(DISTINCT CAST(created_at_utc + INTERVAL '5 hours 30 minutes' AS DATE)) AS active_days,
    COUNT(*) AS attempts,
    COUNT(*) FILTER (WHERE status = 'success') AS success_rows,
    COUNT(*) FILTER (WHERE status = 'refunded') AS refunded_rows,
    COUNT(*) FILTER (WHERE status = 'failed') AS failed_rows,
    ROUND(100.0 * COUNT(*) FILTER (WHERE status IN ('success', 'refunded')) / COUNT(*), 1) AS went_through_pct
FROM raw_payments
GROUP BY app_version
ORDER BY app_version;

-- [Q4 Audit P5b] Payments: daily attempts & success rate for version 6.2 (Nov 9 - Dec 9)
SELECT
    CAST(created_at_utc + INTERVAL '5 hours 30 minutes' AS DATE) AS dt_ist,
    app_version,
    COUNT(*) AS attempts,
    COUNT(*) FILTER (WHERE status IN ('success', 'refunded')) AS went_through,
    ROUND(100.0 * COUNT(*) FILTER (WHERE status IN ('success', 'refunded')) / COUNT(*), 1) AS went_through_pct
FROM raw_payments
WHERE app_version = '6.2'
GROUP BY 1, 2
ORDER BY 1;


-- -----------------------------------------------------------------------------
-- D. PAYWALL TEST AUDIT
-- -----------------------------------------------------------------------------

-- [Q4 Audit T1] Paywall test: duplicates, date range, internal users, first paywall_view match
WITH dup_users AS (
    SELECT
        user_id,
        COUNT(*) AS n_rows,
        COUNT(DISTINCT variant) AS n_variants
    FROM raw_paywall_test
    GROUP BY user_id
    HAVING COUNT(*) > 1
),
first_pv AS (
    SELECT
        user_id,
        MIN(event_ts) AS first_paywall_view
    FROM raw_events
    WHERE event_name = 'paywall_view'
    GROUP BY user_id
)
SELECT
    (SELECT COUNT(*) FROM raw_paywall_test) AS total_rows,
    (SELECT COUNT(DISTINCT user_id) FROM raw_paywall_test) AS distinct_users,
    (SELECT COUNT(*) FROM dup_users) AS repeated_users,
    (SELECT COUNT(*) FROM dup_users WHERE n_variants = 1) AS dup_same_variant,
    (SELECT COUNT(*) FROM dup_users WHERE n_variants = 2) AS dup_both_variants,
    (SELECT COUNT(*) FROM raw_paywall_test WHERE assigned_at < TIMESTAMP '2026-10-12 00:00:00' OR assigned_at >= TIMESTAMP '2026-11-02 00:00:00') AS outside_oct12_nov1_rows,
    (SELECT COUNT(*) FROM raw_paywall_test t JOIN raw_users u ON t.user_id = u.user_id WHERE u.is_internal = 1) AS internal_rows,
    (SELECT COUNT(*) FROM raw_paywall_test t LEFT JOIN raw_users u ON t.user_id = u.user_id WHERE u.user_id IS NULL) AS unknown_user_rows,
    (SELECT COUNT(*) FROM raw_paywall_test t LEFT JOIN first_pv f ON t.user_id = f.user_id WHERE f.first_paywall_view IS NULL) AS missing_paywall_view,
    (SELECT COUNT(*) FROM raw_paywall_test t JOIN first_pv f ON t.user_id = f.user_id WHERE t.assigned_at = f.first_paywall_view) AS exact_match_first_pv,
    (SELECT COUNT(*) FROM raw_paywall_test t JOIN first_pv f ON t.user_id = f.user_id WHERE t.assigned_at > f.first_paywall_view) AS assigned_after_first_pv;

-- [Q4 Audit T1b] Paywall test: 5 example duplicate user_id pairs (all show both variants)
WITH sample_dups AS (
    SELECT user_id
    FROM raw_paywall_test
    GROUP BY user_id
    HAVING COUNT(*) > 1
    ORDER BY user_id
    LIMIT 5
),
first_pv AS (
    SELECT user_id, MIN(event_ts) AS first_paywall_view
    FROM raw_events
    WHERE event_name = 'paywall_view'
    GROUP BY user_id
)
SELECT
    t.user_id,
    t.variant,
    t.assigned_at,
    f.first_paywall_view,
    EPOCH(t.assigned_at - f.first_paywall_view) AS sec_after_first_pv
FROM raw_paywall_test t
JOIN sample_dups d ON t.user_id = d.user_id
LEFT JOIN first_pv f ON t.user_id = f.user_id
ORDER BY t.user_id, t.assigned_at;

-- [Q4 Audit T2] Paywall test: verify all rows after Nov 1 are second assignments (rn = 2) of the 70 duplicate users
WITH ranked AS (
    SELECT
        user_id,
        variant,
        assigned_at,
        COUNT(*) OVER (PARTITION BY user_id) AS rows_for_user,
        COUNT(DISTINCT variant) OVER (PARTITION BY user_id) AS variants_for_user,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY assigned_at ASC, variant ASC) AS rn
    FROM raw_paywall_test
)
SELECT
    COUNT(*) AS rows_after_nov1,
    COUNT(*) FILTER (WHERE rows_for_user = 2 AND variants_for_user = 2) AS in_70_both_variant_dups,
    COUNT(*) FILTER (WHERE rn = 2) AS are_second_assignments,
    COUNT(*) FILTER (WHERE rn = 1) AS are_first_assignments,
    MIN(assigned_at) AS min_post_nov1_ts,
    MAX(assigned_at) AS max_post_nov1_ts
FROM ranked
WHERE assigned_at >= TIMESTAMP '2026-11-02 00:00:00';

-- [Q4 Audit T2b] Paywall test: 5 example rows with assigned_at outside Oct 12 - Nov 1
WITH ranked AS (
    SELECT
        user_id,
        variant,
        assigned_at,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY assigned_at ASC, variant ASC) AS rn
    FROM raw_paywall_test
)
SELECT
    user_id,
    variant,
    assigned_at,
    rn AS assignment_order
FROM ranked
WHERE assigned_at < TIMESTAMP '2026-10-12 00:00:00'
   OR assigned_at >= TIMESTAMP '2026-11-02 00:00:00'
ORDER BY assigned_at
LIMIT 5;

-- [Q4 Audit T2c] Paywall test: check if the 70 repeated users cluster by first-assignment date
WITH ranked AS (
    SELECT
        user_id,
        assigned_at,
        COUNT(*) OVER (PARTITION BY user_id) AS rows_for_user,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY assigned_at ASC, variant ASC) AS rn
    FROM raw_paywall_test
),
first_assign AS (
    SELECT
        CAST(r.assigned_at AS DATE) AS first_assign_date,
        (r.rows_for_user > 1) AS is_repeat
    FROM ranked r
    JOIN raw_users u ON r.user_id = u.user_id
    WHERE r.rn = 1
      AND u.is_internal = 0
)
SELECT
    first_assign_date,
    COUNT(*) AS total_users,
    COUNT(*) FILTER (WHERE is_repeat) AS repeat_users,
    ROUND(100.0 * COUNT(*) FILTER (WHERE is_repeat) / COUNT(*), 2) AS repeat_pct
FROM first_assign
GROUP BY first_assign_date
ORDER BY first_assign_date;

-- [Q4 Audit T2d] Paywall test: check if the 70 repeated users cluster by app_version or RAM tier
WITH ranked AS (
    SELECT
        user_id,
        COUNT(*) OVER (PARTITION BY user_id) AS rows_for_user,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY assigned_at ASC, variant ASC) AS rn
    FROM raw_paywall_test
),
first_pv_ver AS (
    SELECT
        user_id,
        app_version,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY event_ts ASC, event_id ASC) AS rn
    FROM raw_events
    WHERE event_name = 'paywall_view'
),
base AS (
    SELECT
        r.user_id,
        (r.rows_for_user > 1) AS is_repeat,
        u.device_ram_tier,
        v.app_version
    FROM ranked r
    JOIN raw_users u ON r.user_id = u.user_id
    LEFT JOIN first_pv_ver v ON r.user_id = v.user_id AND v.rn = 1
    WHERE r.rn = 1
      AND u.is_internal = 0
)
SELECT 'device_ram_tier' AS dimension, device_ram_tier AS value,
       COUNT(*) AS total_users,
       COUNT(*) FILTER (WHERE is_repeat) AS repeat_users,
       ROUND(100.0 * COUNT(*) FILTER (WHERE is_repeat) / COUNT(*), 2) AS repeat_pct
FROM base GROUP BY 1, 2
UNION ALL
SELECT 'app_version', app_version,
       COUNT(*),
       COUNT(*) FILTER (WHERE is_repeat),
       ROUND(100.0 * COUNT(*) FILTER (WHERE is_repeat) / COUNT(*), 2)
FROM base GROUP BY 1, 2
ORDER BY 1, 2;

-- [Q4 Audit T3] Paywall test: 5 example internal user rows
SELECT t.user_id, t.variant, t.assigned_at, u.is_internal
FROM raw_paywall_test t
JOIN raw_users u ON t.user_id = u.user_id
WHERE u.is_internal = 1
ORDER BY t.user_id
LIMIT 5;


-- -----------------------------------------------------------------------------
-- E. MARKETING SPEND AUDIT
-- -----------------------------------------------------------------------------

-- [Q4 Audit M1] Marketing: coverage, missing days, duplicates, nulls, odd/negative values
WITH expected_calendar AS (
    SELECT CAST(d AS DATE) AS dt, c.campaign_id
    FROM generate_series(DATE '2026-09-01', DATE '2026-12-09', INTERVAL '1 day') t(d)
    CROSS JOIN (SELECT DISTINCT campaign_id FROM raw_marketing_spend) c
)
SELECT
    (SELECT COUNT(*) FROM raw_marketing_spend) AS total_rows,
    (SELECT COUNT(*) FROM expected_calendar) AS expected_rows,
    (SELECT COUNT(*) FROM expected_calendar ec LEFT JOIN raw_marketing_spend m ON ec.dt = m.date AND ec.campaign_id = m.campaign_id WHERE m.date IS NULL) AS missing_day_campaign_rows,
    (SELECT COUNT(*) FROM (SELECT date, campaign_id FROM raw_marketing_spend GROUP BY 1, 2 HAVING COUNT(*) > 1)) AS duplicate_key_rows,
    (SELECT COUNT(*) FROM raw_marketing_spend WHERE spend_inr IS NULL OR spend_inr <= 0) AS null_or_nonpos_spend,
    (SELECT COUNT(*) FROM raw_marketing_spend WHERE clicks > impressions OR platform_installs > clicks) AS funnel_inversion_rows;

-- [Q4 Audit M2] Marketing: spend summary by campaign (spot odd outliers)
SELECT
    channel,
    campaign_id,
    COUNT(*) AS days,
    ROUND(MIN(spend_inr), 2) AS min_spend,
    ROUND(MEDIAN(spend_inr), 2) AS median_spend,
    ROUND(MAX(spend_inr), 2) AS max_spend,
    ROUND(SUM(spend_inr), 2) AS total_spend
FROM raw_marketing_spend
GROUP BY 1, 2
ORDER BY 1, 2;

-- [Q4 Audit M2b] Marketing: M_BUYER Oct 11-17 (100x paise bug on Oct 13-15)
SELECT
    date,
    campaign_id,
    spend_inr,
    impressions,
    clicks,
    platform_installs,
    ROUND(spend_inr / platform_installs, 2) AS cost_per_platform_install,
    ROUND(spend_inr / clicks, 2) AS cpc
FROM raw_marketing_spend
WHERE campaign_id = 'M_BUYER'
  AND date BETWEEN DATE '2026-10-11' AND DATE '2026-10-17'
ORDER BY date;

-- [Q4 Audit M2c] Marketing: INF_REELS before vs after Oct 28 (real budget ramp-up, not a bug)
SELECT
    CASE WHEN date < DATE '2026-10-28' THEN '2026-09-01 to 2026-10-27' ELSE '2026-10-28 to 2026-12-09' END AS period,
    COUNT(*) AS days,
    ROUND(AVG(spend_inr), 2) AS avg_daily_spend,
    ROUND(AVG(impressions), 0) AS avg_impressions,
    ROUND(AVG(platform_installs), 0) AS avg_platform_installs,
    ROUND(SUM(spend_inr) / SUM(platform_installs), 2) AS cost_per_platform_install
FROM raw_marketing_spend
WHERE campaign_id = 'INF_REELS'
GROUP BY 1
ORDER BY 1;

-- [Q4 Audit M3] Marketing: platform_installs vs actual non-internal signups (Sep 10 - Dec 9 only)
WITH actual_signups AS (
    SELECT
        CAST(signup_at AS DATE) AS dt,
        campaign_id,
        COUNT(*) AS signups
    FROM raw_users
    WHERE is_internal = 0
      AND campaign_id IS NOT NULL
    GROUP BY 1, 2
)
SELECT
    m.channel,
    m.campaign_id,
    SUM(m.platform_installs) AS platform_installs,
    SUM(COALESCE(s.signups, 0)) AS actual_signups,
    ROUND(SUM(m.platform_installs) * 1.0 / NULLIF(SUM(COALESCE(s.signups, 0)), 0), 2) AS platform_to_actual_ratio,
    COUNT(*) FILTER (WHERE COALESCE(s.signups, 0) > m.platform_installs) AS days_actual_gt_platform
FROM raw_marketing_spend m
LEFT JOIN actual_signups s
    ON m.date = s.dt
   AND m.campaign_id = s.campaign_id
WHERE m.date >= DATE '2026-09-10'
GROUP BY 1, 2
ORDER BY 1, 2;

-- [Q4 Audit M3b] Marketing: 5 example daily comparisons (INF_REELS Nov 1-5)
WITH actual_signups AS (
    SELECT CAST(signup_at AS DATE) AS dt, campaign_id, COUNT(*) AS signups
    FROM raw_users
    WHERE is_internal = 0 AND campaign_id IS NOT NULL
    GROUP BY 1, 2
)
SELECT
    m.date,
    m.campaign_id,
    m.spend_inr,
    m.platform_installs,
    COALESCE(s.signups, 0) AS actual_signups,
    ROUND(m.platform_installs * 1.0 / NULLIF(s.signups, 0), 2) AS ratio
FROM raw_marketing_spend m
LEFT JOIN actual_signups s ON m.date = s.dt AND m.campaign_id = s.campaign_id
WHERE m.campaign_id = 'INF_REELS'
  AND m.date BETWEEN DATE '2026-11-01' AND DATE '2026-11-05'
ORDER BY m.date;


-- =============================================================================
-- CLEAN VIEWS (raw tables stay untouched)
-- =============================================================================

-- [Clean View] users_clean: remove internal accounts, standardize state names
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

-- [Clean View] events_clean: deduplicate event_id, remove internal accounts
CREATE OR REPLACE VIEW events_clean AS
WITH dedup_events AS (
    SELECT
        event_id,
        user_id,
        event_ts,
        event_name,
        app_version,
        ROW_NUMBER() OVER (PARTITION BY event_id ORDER BY event_ts, user_id) AS rn
    FROM raw_events
)
SELECT
    e.event_id,
    e.user_id,
    e.event_ts,
    e.event_name,
    e.app_version
FROM dedup_events e
JOIN users_clean u ON e.user_id = u.user_id
WHERE e.rn = 1;

-- [Clean View] payments_clean: UTC->IST, keep earliest row per gateway_txn_id, remove internal users
-- Note: pre-export users (not in users.csv) are kept with in_users_table = FALSE for total gateway/revenue tracking.
CREATE OR REPLACE VIEW payments_clean AS
WITH dedup_payments AS (
    SELECT
        payment_id,
        gateway_txn_id,
        user_id,
        created_at_utc,
        created_at_utc + INTERVAL '5 hours 30 minutes' AS created_at_ist,
        plan,
        amount_inr,
        status,
        app_version,
        ROW_NUMBER() OVER (PARTITION BY gateway_txn_id ORDER BY created_at_utc ASC, payment_id ASC) AS rn
    FROM raw_payments
)
SELECT
    p.payment_id,
    p.gateway_txn_id,
    p.user_id,
    p.created_at_utc,
    p.created_at_ist,
    p.plan,
    p.amount_inr,
    p.status,
    p.app_version,
    (u.user_id IS NOT NULL) AS in_users_table
FROM dedup_payments p
LEFT JOIN raw_users u ON p.user_id = u.user_id
WHERE p.rn = 1
  AND COALESCE(u.is_internal, 0) = 0;

-- [Clean View] paywall_clean (MAIN): remove internal users AND exclude all 70 cross-over users
CREATE OR REPLACE VIEW paywall_clean AS
WITH dup_users AS (
    SELECT user_id
    FROM raw_paywall_test
    GROUP BY user_id
    HAVING COUNT(*) > 1
)
SELECT
    t.user_id,
    t.variant,
    t.assigned_at
FROM raw_paywall_test t
JOIN users_clean u ON t.user_id = u.user_id
WHERE t.user_id NOT IN (SELECT user_id FROM dup_users);

-- [Sensitivity View] paywall_first_assignment: remove internal users, keep first assignment only for the 70 dup users
CREATE OR REPLACE VIEW paywall_first_assignment AS
WITH ranked_assignments AS (
    SELECT
        user_id,
        variant,
        assigned_at,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY assigned_at ASC, variant ASC) AS rn
    FROM raw_paywall_test
)
SELECT
    r.user_id,
    r.variant,
    r.assigned_at
FROM ranked_assignments r
JOIN users_clean u ON r.user_id = u.user_id
WHERE r.rn = 1;

-- [Clean View] marketing_clean: fix M_BUYER Oct 13-15 spend recorded in paise (divide by 100)
CREATE OR REPLACE VIEW marketing_clean AS
SELECT
    date,
    channel,
    campaign_id,
    CASE
        WHEN campaign_id = 'M_BUYER' AND date BETWEEN DATE '2026-10-13' AND DATE '2026-10-15'
            THEN ROUND(spend_inr / 100.0, 2)
        ELSE spend_inr
    END AS spend_inr,
    spend_inr AS raw_spend_inr,
    (campaign_id = 'M_BUYER' AND date BETWEEN DATE '2026-10-13' AND DATE '2026-10-15') AS spend_divided_by_100,
    impressions,
    clicks,
    platform_installs
FROM raw_marketing_spend;


-- =============================================================================
-- POST-CLEAN CHECKS & BEFORE-VS-AFTER IMPACT TABLE
-- =============================================================================

-- [Q4 Audit T4] Paywall test: A/B balance on paywall_clean (MAIN: 70 dup users excluded)
WITH first_pv_ver AS (
    SELECT
        user_id,
        app_version,
        ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY event_ts ASC, event_id ASC) AS rn
    FROM events_clean
    WHERE event_name = 'paywall_view'
),
base AS (
    SELECT
        t.user_id,
        t.variant,
        u.device_ram_tier,
        u.acquisition_channel,
        v.app_version
    FROM paywall_clean t
    JOIN users_clean u ON t.user_id = u.user_id
    LEFT JOIN first_pv_ver v ON t.user_id = v.user_id AND v.rn = 1
)
SELECT 'device_ram_tier' AS dimension, device_ram_tier AS value,
       COUNT(*) FILTER (WHERE variant = 'A') AS users_a,
       COUNT(*) FILTER (WHERE variant = 'B') AS users_b,
       ROUND(100.0 * COUNT(*) FILTER (WHERE variant = 'B') / COUNT(*), 1) AS pct_b
FROM base GROUP BY 1, 2
UNION ALL
SELECT 'acquisition_channel', acquisition_channel,
       COUNT(*) FILTER (WHERE variant = 'A'),
       COUNT(*) FILTER (WHERE variant = 'B'),
       ROUND(100.0 * COUNT(*) FILTER (WHERE variant = 'B') / COUNT(*), 1)
FROM base GROUP BY 1, 2
UNION ALL
SELECT 'app_version', app_version,
       COUNT(*) FILTER (WHERE variant = 'A'),
       COUNT(*) FILTER (WHERE variant = 'B'),
       ROUND(100.0 * COUNT(*) FILTER (WHERE variant = 'B') / COUNT(*), 1)
FROM base GROUP BY 1, 2
ORDER BY 1, 2;

-- [Q4 Audit T4b] Paywall test: overall counts comparing MAIN vs SENSITIVITY view
SELECT
    'Main (exclude 70 cross-overs)' AS view_option,
    COUNT(*) AS total_users,
    COUNT(*) FILTER (WHERE variant = 'A') AS users_a,
    COUNT(*) FILTER (WHERE variant = 'B') AS users_b,
    ROUND(100.0 * COUNT(*) FILTER (WHERE variant = 'B') / COUNT(*), 2) AS pct_b,
    CAST(MIN(assigned_at) AS VARCHAR) AS min_assigned,
    CAST(MAX(assigned_at) AS VARCHAR) AS max_assigned
FROM paywall_clean
UNION ALL
SELECT
    'Sensitivity (first assignment only)',
    COUNT(*),
    COUNT(*) FILTER (WHERE variant = 'A'),
    COUNT(*) FILTER (WHERE variant = 'B'),
    ROUND(100.0 * COUNT(*) FILTER (WHERE variant = 'B') / COUNT(*), 2),
    CAST(MIN(assigned_at) AS VARCHAR),
    CAST(MAX(assigned_at) AS VARCHAR)
FROM paywall_first_assignment;

-- [Q4 Audit Check Clean] Verify clean view row counts and paywall date bounds
SELECT 'users_clean' AS view_name, COUNT(*) AS rows, CAST(MIN(signup_at) AS VARCHAR) AS min_dt, CAST(MAX(signup_at) AS VARCHAR) AS max_dt FROM users_clean
UNION ALL
SELECT 'events_clean', COUNT(*), CAST(MIN(event_ts) AS VARCHAR), CAST(MAX(event_ts) AS VARCHAR) FROM events_clean
UNION ALL
SELECT 'payments_clean (all external)', COUNT(*), CAST(MIN(created_at_ist) AS VARCHAR), CAST(MAX(created_at_ist) AS VARCHAR) FROM payments_clean
UNION ALL
SELECT 'payments_clean (cohort only)', COUNT(*), CAST(MIN(created_at_ist) AS VARCHAR), CAST(MAX(created_at_ist) AS VARCHAR) FROM payments_clean WHERE in_users_table
UNION ALL
SELECT 'paywall_clean (main)', COUNT(*), CAST(MIN(assigned_at) AS VARCHAR), CAST(MAX(assigned_at) AS VARCHAR) FROM paywall_clean
UNION ALL
SELECT 'paywall_first_assignment (sens)', COUNT(*), CAST(MIN(assigned_at) AS VARCHAR), CAST(MAX(assigned_at) AS VARCHAR) FROM paywall_first_assignment
UNION ALL
SELECT 'marketing_clean', COUNT(*), CAST(MIN(date) AS VARCHAR), CAST(MAX(date) AS VARCHAR) FROM marketing_clean;

-- [Q4 Summary] Before vs after each cleaning step (paid users, conversion %, net revenue)
-- Cohort metrics use signups in users.csv (or users_clean). Total net revenue includes pre-export payers.
WITH
-- Step 0: Completely raw (all raw_payments matched to raw_users for cohort; all raw_payments for total revenue)
s0_raw AS (
    SELECT
        '0. Raw (no cleaning)' AS step,
        (SELECT COUNT(*) FROM raw_users) AS signups,
        (SELECT COUNT(DISTINCT p.user_id) FROM raw_payments p JOIN raw_users u ON p.user_id = u.user_id WHERE p.status IN ('success', 'refunded')) AS cohort_paid_users,
        (SELECT SUM(p.amount_inr) FROM raw_payments p JOIN raw_users u ON p.user_id = u.user_id WHERE p.status = 'success') AS cohort_net_revenue,
        (SELECT COUNT(DISTINCT user_id) FROM raw_payments WHERE status IN ('success', 'refunded')) AS all_paid_users,
        (SELECT SUM(amount_inr) FROM raw_payments WHERE status = 'success') AS all_net_revenue
),
-- Step 1: Deduplicate gateway_txn_id (keep earliest attempt)
dedup_pay AS (
    SELECT *
    FROM (
        SELECT *, ROW_NUMBER() OVER (PARTITION BY gateway_txn_id ORDER BY created_at_utc ASC, payment_id ASC) AS rn
        FROM raw_payments
    )
    WHERE rn = 1
),
s1_dedup_pay AS (
    SELECT
        '1. + Deduplicate gateway_txn_id' AS step,
        (SELECT COUNT(*) FROM raw_users) AS signups,
        (SELECT COUNT(DISTINCT p.user_id) FROM dedup_pay p JOIN raw_users u ON p.user_id = u.user_id WHERE p.status IN ('success', 'refunded')) AS cohort_paid_users,
        (SELECT SUM(p.amount_inr) FROM dedup_pay p JOIN raw_users u ON p.user_id = u.user_id WHERE p.status = 'success') AS cohort_net_revenue,
        (SELECT COUNT(DISTINCT user_id) FROM dedup_pay WHERE status IN ('success', 'refunded')) AS all_paid_users,
        (SELECT SUM(amount_inr) FROM dedup_pay WHERE status = 'success') AS all_net_revenue
),
-- Step 2: Exclude internal users (is_internal = 1)
s2_clean_final AS (
    SELECT
        '2. + Exclude is_internal = 1 (CLEAN)' AS step,
        (SELECT COUNT(*) FROM users_clean) AS signups,
        (SELECT COUNT(DISTINCT p.user_id) FROM payments_clean p WHERE p.in_users_table AND p.status IN ('success', 'refunded')) AS cohort_paid_users,
        (SELECT SUM(p.amount_inr) FROM payments_clean p WHERE p.in_users_table AND p.status = 'success') AS cohort_net_revenue,
        (SELECT COUNT(DISTINCT p.user_id) FROM payments_clean p WHERE p.status IN ('success', 'refunded')) AS all_paid_users,
        (SELECT SUM(p.amount_inr) FROM payments_clean p WHERE p.status = 'success') AS all_net_revenue
),
-- Naive comparison: raw payments divided by raw signups WITHOUT excluding pre-export users
s_naive AS (
    SELECT
        'Naive trap: all raw payers / raw signups' AS step,
        (SELECT COUNT(*) FROM raw_users) AS signups,
        (SELECT COUNT(DISTINCT user_id) FROM raw_payments WHERE status IN ('success', 'refunded')) AS cohort_paid_users,
        (SELECT SUM(amount_inr) FROM raw_payments WHERE status = 'success') AS cohort_net_revenue,
        (SELECT COUNT(DISTINCT user_id) FROM raw_payments WHERE status IN ('success', 'refunded')) AS all_paid_users,
        (SELECT SUM(amount_inr) FROM raw_payments WHERE status = 'success') AS all_net_revenue
)
SELECT
    step,
    signups,
    cohort_paid_users,
    ROUND(100.0 * cohort_paid_users / signups, 2) AS cohort_conv_pct,
    cohort_net_revenue,
    all_paid_users,
    all_net_revenue
FROM (
    SELECT * FROM s0_raw
    UNION ALL SELECT * FROM s1_dedup_pay
    UNION ALL SELECT * FROM s2_clean_final
    UNION ALL SELECT * FROM s_naive
);

-- [Q4 Summary M] Marketing spend before vs after paise fix (M_BUYER Oct 13-15)
SELECT
    'Before (raw_marketing_spend)' AS version,
    CAST(ROUND(SUM(spend_inr), 2) AS DECIMAL(14, 2)) AS total_spend_sep1_dec9,
    CAST(ROUND(SUM(spend_inr) FILTER (WHERE campaign_id = 'M_BUYER'), 2) AS DECIMAL(14, 2)) AS m_buyer_spend
FROM raw_marketing_spend
UNION ALL
SELECT
    'After (marketing_clean)',
    CAST(ROUND(SUM(spend_inr), 2) AS DECIMAL(14, 2)),
    CAST(ROUND(SUM(spend_inr) FILTER (WHERE campaign_id = 'M_BUYER'), 2) AS DECIMAL(14, 2))
FROM marketing_clean;


-- =============================================================================
-- QUESTION 1: CONVERSION (25 points) — clean views only
-- Export ends at end of 2026-12-09 IST (cutoff = 2026-12-10 00:00:00 IST).
-- =============================================================================

-- [Q1.0 Helper View] One row per non-internal signup with first paid timestamp & 7-day flags
CREATE OR REPLACE VIEW user_conversion_base AS
WITH first_paid AS (
    SELECT
        user_id,
        MIN(created_at_ist) AS first_paid_at
    FROM payments_clean
    WHERE in_users_table
      AND status IN ('success', 'refunded')
    GROUP BY user_id
),
first_attempt AS (
    SELECT
        user_id,
        MIN(created_at_ist) AS first_attempt_at
    FROM payments_clean
    WHERE in_users_table
    GROUP BY user_id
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
),
last_ev_7d AS (
    SELECT
        u.user_id,
        e.app_version,
        ROW_NUMBER() OVER (PARTITION BY u.user_id ORDER BY e.event_ts DESC, e.event_id DESC) AS rn
    FROM users_clean u
    JOIN events_clean e
      ON u.user_id = e.user_id
     AND e.event_ts <= u.signup_at + INTERVAL '7 days'
)
SELECT
    u.user_id,
    u.signup_at,
    DATE_TRUNC('week', u.signup_at)::DATE AS signup_week,
    u.state,
    u.device_ram_tier,
    u.acquisition_channel,
    COALESCE(u.campaign_id, 'organic') AS campaign_id,
    EPOCH(TIMESTAMP '2026-12-10 00:00:00' - u.signup_at) / 86400.0 AS obs_days,
    fp.first_paid_at,
    CASE WHEN fp.first_paid_at IS NOT NULL THEN 1 ELSE 0 END AS paid_ever,
    CASE WHEN fp.first_paid_at <= u.signup_at + INTERVAL '3 days'  THEN 1 ELSE 0 END AS paid_3d,
    CASE WHEN fp.first_paid_at <= u.signup_at + INTERVAL '7 days'  THEN 1 ELSE 0 END AS paid_7d,
    CASE WHEN fp.first_paid_at <= u.signup_at + INTERVAL '14 days' THEN 1 ELSE 0 END AS paid_14d,
    CASE WHEN fa.first_attempt_at <= u.signup_at + INTERVAL '7 days' THEN 1 ELSE 0 END AS attempt_7d,
    ev.vl_7d,
    ev.cs_7d,
    ev.pv_7d,
    ev.ps_7d,
    COALESCE(lv.app_version, 'no_event_7d') AS app_version_7d
FROM users_clean u
LEFT JOIN first_paid fp ON u.user_id = fp.user_id
LEFT JOIN first_attempt fa ON u.user_id = fa.user_id
LEFT JOIN ev_7d ev ON u.user_id = ev.user_id
LEFT JOIN last_ev_7d lv ON u.user_id = lv.user_id AND lv.rn = 1;


-- [Q1.1] Rebuild Head of Product's chart (clean paid_ever vs raw success-only matching the PDF)
WITH raw_paid_success_only AS (
    SELECT DISTINCT user_id
    FROM raw_payments
    WHERE status = 'success'
),
raw_by_wk AS (
    SELECT
        DATE_TRUNC('week', u.signup_at)::DATE AS signup_week,
        COUNT(*) AS raw_signups,
        ROUND(100.0 * COUNT(rps.user_id) / COUNT(*), 1) AS raw_success_only_pct
    FROM raw_users u
    LEFT JOIN raw_paid_success_only rps ON u.user_id = rps.user_id
    GROUP BY 1
),
clean_by_wk AS (
    SELECT
        signup_week,
        COUNT(*) AS clean_signups,
        SUM(paid_ever) AS clean_paid_ever,
        ROUND(100.0 * AVG(paid_ever), 2) AS clean_paid_ever_pct
    FROM user_conversion_base
    GROUP BY 1
)
SELECT
    c.signup_week,
    c.clean_signups,
    c.clean_paid_ever,
    c.clean_paid_ever_pct,
    r.raw_success_only_pct AS hop_pdf_repro_pct,
    ROUND(c.clean_paid_ever_pct - r.raw_success_only_pct, 2) AS diff_pp
FROM clean_by_wk c
JOIN raw_by_wk r ON c.signup_week = r.signup_week
ORDER BY c.signup_week;


-- [Q1.2a] Maturity bias: share of eventual payers paying within 1, 3, 7, 14, 30 days (users aged >= 30 days)
WITH mature_30d AS (
    SELECT
        user_id,
        EPOCH(first_paid_at - signup_at) / 86400.0 AS days_to_pay
    FROM user_conversion_base
    WHERE obs_days >= 30
)
SELECT
    w.window_days,
    (SELECT COUNT(*) FROM mature_30d) AS cohort_signups_30d_plus,
    (SELECT COUNT(*) FROM mature_30d WHERE days_to_pay IS NOT NULL) AS eventual_payers,
    COUNT(*) FILTER (WHERE m.days_to_pay <= w.window_days) AS paid_within_window,
    ROUND(100.0 * COUNT(*) FILTER (WHERE m.days_to_pay <= w.window_days)
          / (SELECT COUNT(*) FROM mature_30d WHERE days_to_pay IS NOT NULL), 2) AS share_of_eventual_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE m.days_to_pay <= w.window_days)
          / (SELECT COUNT(*) FROM mature_30d), 2) AS conv_rate_pct
FROM mature_30d m
CROSS JOIN (VALUES (1), (3), (7), (14), (30)) w(window_days)
GROUP BY w.window_days
ORDER BY w.window_days;


-- [Q1.2b] Weekly conversion with complete cohorts only: 3-day, 7-day, and 14-day windows
SELECT
    signup_week,
    COUNT(*) AS total_signups,
    COUNT(*) FILTER (WHERE obs_days >= 3) AS elig_3d,
    ROUND(100.0 * AVG(paid_3d) FILTER (WHERE obs_days >= 3), 2) AS conv_3d_pct,
    COUNT(*) FILTER (WHERE obs_days >= 7) AS elig_7d,
    ROUND(100.0 * AVG(paid_7d) FILTER (WHERE obs_days >= 7), 2) AS conv_7d_pct,
    COUNT(*) FILTER (WHERE obs_days >= 14) AS elig_14d,
    ROUND(100.0 * AVG(paid_14d) FILTER (WHERE obs_days >= 14), 2) AS conv_14d_pct,
    CASE
        WHEN signup_week = DATE '2026-09-07' THEN 'partial week (starts Thu Sep 10)'
        WHEN COUNT(*) FILTER (WHERE obs_days >= 7) = COUNT(*) THEN 'complete (7d)'
        WHEN COUNT(*) FILTER (WHERE obs_days >= 7) > 0 THEN 'incomplete (7d)'
        ELSE 'too recent (<7d)'
    END AS week_status
FROM user_conversion_base
GROUP BY signup_week
ORDER BY signup_week;


-- [Q1.3] Period summary (7-day conversion on complete 7d cohorts)
-- Baseline: 2026-09-14 to 2026-10-11 (4 full weeks before paywall test, influencer scale-up, and v6.2)
-- Paywall test window: 2026-10-12 to 2026-10-25 (shown separately to explain the early-Oct spike)
-- Recent: 2026-11-09 to 2026-11-29 (3 full weeks, complete 7d observation, influencer + v6.2 active)
WITH periods AS (
    SELECT
        CASE
            WHEN signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12' THEN '1_baseline_sep14_oct11'
            WHEN signup_at >= TIMESTAMP '2026-10-12' AND signup_at < TIMESTAMP '2026-10-26' THEN '2_paywall_test_oct12_oct25'
            WHEN signup_at >= TIMESTAMP '2026-10-26' AND signup_at < TIMESTAMP '2026-11-09' THEN '3_inf_scale_pre62_oct26_nov08'
            WHEN signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30' THEN '4_recent_nov09_nov29'
        END AS period,
        paid_7d
    FROM user_conversion_base
    WHERE obs_days >= 7
),
agg AS (
    SELECT
        period,
        COUNT(*) AS signups,
        SUM(paid_7d) AS paid_7d,
        AVG(paid_7d) AS p
    FROM periods
    WHERE period IS NOT NULL
    GROUP BY period
)
SELECT
    period,
    signups,
    paid_7d,
    ROUND(100.0 * p, 2) AS conv_7d_pct
FROM agg
ORDER BY period;


-- [Q1.3b] Exact difference & 95% CI: Baseline (Sep 14-Oct 11) vs Recent (Nov 9-Nov 29), and vs Oct 12-25
WITH p AS (
    SELECT
        COUNT(*) FILTER (WHERE signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12') AS n_base,
        SUM(paid_7d) FILTER (WHERE signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12') AS x_base,
        COUNT(*) FILTER (WHERE signup_at >= TIMESTAMP '2026-10-12' AND signup_at < TIMESTAMP '2026-10-26') AS n_oct,
        SUM(paid_7d) FILTER (WHERE signup_at >= TIMESTAMP '2026-10-12' AND signup_at < TIMESTAMP '2026-10-26') AS x_oct,
        COUNT(*) FILTER (WHERE signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30') AS n_rec,
        SUM(paid_7d) FILTER (WHERE signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30') AS x_rec
    FROM user_conversion_base
),
calc AS (
    SELECT
        'Baseline (Sep 14-Oct 11) -> Recent (Nov 9-Nov 29)' AS comparison,
        n_base AS n1, x_base AS x1, n_rec AS n2, x_rec AS x2,
        x_base * 1.0 / n_base AS p1,
        x_rec * 1.0 / n_rec AS p2
    FROM p
    UNION ALL
    SELECT
        'Paywall test (Oct 12-Oct 25) -> Recent (Nov 9-Nov 29)',
        n_oct, x_oct, n_rec, x_rec,
        x_oct * 1.0 / n_oct,
        x_rec * 1.0 / n_rec
    FROM p
    UNION ALL
    SELECT
        'Baseline (Sep 14-Oct 11) -> Paywall test (Oct 12-Oct 25)',
        n_base, x_base, n_oct, x_oct,
        x_base * 1.0 / n_base,
        x_oct * 1.0 / n_oct
    FROM p
)
SELECT
    comparison,
    ROUND(100.0 * p1, 2) AS rate_1_pct,
    ROUND(100.0 * p2, 2) AS rate_2_pct,
    ROUND(100.0 * (p2 - p1), 2) AS diff_pp,
    ROUND(100.0 * (p2 - p1 - 1.96 * SQRT(p1 * (1 - p1) / n1 + p2 * (1 - p2) / n2)), 2) AS ci95_low_pp,
    ROUND(100.0 * (p2 - p1 + 1.96 * SQRT(p1 * (1 - p1) / n1 + p2 * (1 - p2) / n2)), 2) AS ci95_high_pp
FROM calc;


-- [Q1.4a] Who: Baseline vs Recent by channel, campaign, state, RAM tier, and app_version (with shares!)
WITH seg AS (
    SELECT
        CASE
            WHEN signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12' THEN 'base'
            WHEN signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30' THEN 'rec'
        END AS period,
        acquisition_channel,
        campaign_id,
        state,
        device_ram_tier,
        app_version_7d,
        paid_7d
    FROM user_conversion_base
    WHERE (signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12')
       OR (signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30')
),
totals AS (
    SELECT
        COUNT(*) FILTER (WHERE period = 'base') AS n_base_tot,
        COUNT(*) FILTER (WHERE period = 'rec')  AS n_rec_tot
    FROM seg
),
melted AS (
    SELECT 'channel' AS dimension, acquisition_channel AS value, period, paid_7d FROM seg
    UNION ALL SELECT 'campaign', campaign_id, period, paid_7d FROM seg
    UNION ALL SELECT 'state', state, period, paid_7d FROM seg
    UNION ALL SELECT 'ram_tier', device_ram_tier, period, paid_7d FROM seg
    UNION ALL SELECT 'app_version_7d', app_version_7d, period, paid_7d FROM seg
)
SELECT
    m.dimension,
    m.value,
    COUNT(*) FILTER (WHERE m.period = 'base') AS base_n,
    ROUND(100.0 * COUNT(*) FILTER (WHERE m.period = 'base') / MAX(t.n_base_tot), 1) AS base_share_pct,
    ROUND(100.0 * AVG(m.paid_7d) FILTER (WHERE m.period = 'base'), 2) AS base_c7d_pct,
    COUNT(*) FILTER (WHERE m.period = 'rec') AS rec_n,
    ROUND(100.0 * COUNT(*) FILTER (WHERE m.period = 'rec') / MAX(t.n_rec_tot), 1) AS rec_share_pct,
    ROUND(100.0 * AVG(m.paid_7d) FILTER (WHERE m.period = 'rec'), 2) AS rec_c7d_pct,
    ROUND(100.0 * (AVG(m.paid_7d) FILTER (WHERE m.period = 'rec') - AVG(m.paid_7d) FILTER (WHERE m.period = 'base')), 2) AS diff_pp
FROM melted m
CROSS JOIN totals t
GROUP BY m.dimension, m.value
ORDER BY m.dimension, m.value;


-- [Q1.4b] Who: Baseline vs Recent crossed by channel x RAM tier (users, shares, and rates)
WITH seg AS (
    SELECT
        CASE
            WHEN signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12' THEN 'base'
            WHEN signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30' THEN 'rec'
        END AS period,
        acquisition_channel,
        device_ram_tier,
        paid_7d
    FROM user_conversion_base
    WHERE (signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12')
       OR (signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30')
),
totals AS (
    SELECT
        COUNT(*) FILTER (WHERE period = 'base') AS nb_tot,
        COUNT(*) FILTER (WHERE period = 'rec')  AS nr_tot
    FROM seg
)
SELECT
    s.acquisition_channel,
    s.device_ram_tier,
    COUNT(*) FILTER (WHERE s.period = 'base') AS base_n,
    ROUND(100.0 * COUNT(*) FILTER (WHERE s.period = 'base') / MAX(t.nb_tot), 2) AS base_share_pct,
    ROUND(100.0 * AVG(s.paid_7d) FILTER (WHERE s.period = 'base'), 2) AS base_c7d_pct,
    COUNT(*) FILTER (WHERE s.period = 'rec') AS rec_n,
    ROUND(100.0 * COUNT(*) FILTER (WHERE s.period = 'rec') / MAX(t.nr_tot), 2) AS rec_share_pct,
    ROUND(100.0 * AVG(s.paid_7d) FILTER (WHERE s.period = 'rec'), 2) AS rec_c7d_pct,
    ROUND(100.0 * (AVG(s.paid_7d) FILTER (WHERE s.period = 'rec') - AVG(s.paid_7d) FILTER (WHERE s.period = 'base')), 2) AS diff_pp
FROM seg s
CROSS JOIN totals t
GROUP BY s.acquisition_channel, s.device_ram_tier
ORDER BY s.acquisition_channel, s.device_ram_tier;


-- [Q1.5a] Weekly 7-day funnel (complete 7-day cohorts only)
SELECT
    signup_week,
    COUNT(*) AS signups,
    ROUND(100.0 * AVG(vl_7d), 1) AS view_listing_pct,
    ROUND(100.0 * AVG(cs_7d), 1) AS contact_seller_pct,
    ROUND(100.0 * AVG(pv_7d), 1) AS paywall_view_pct,
    ROUND(100.0 * AVG(ps_7d), 1) AS payment_start_pct,
    ROUND(100.0 * AVG(attempt_7d), 1) AS attempt_pct,
    ROUND(100.0 * AVG(paid_7d), 2) AS paid_7d_pct,
    ROUND(100.0 * SUM(paid_7d) / NULLIF(SUM(attempt_7d), 0), 1) AS paid_given_attempt_pct
FROM user_conversion_base
WHERE obs_days >= 7
GROUP BY signup_week
ORDER BY signup_week;


-- [Q1.5b] Payment_start -> attempt -> success within 7 days by app_version and RAM tier (all complete 7d users)
-- Uses app_version at the payment attempt (avoids misclassifying users who upgraded mid-week).
WITH attempt_agg AS (
    SELECT
        u.user_id,
        u.device_ram_tier,
        MIN(p.app_version) AS first_att_ver,
        MAX(CASE WHEN p.status IN ('success', 'refunded') THEN 1 ELSE 0 END) AS did_pay
    FROM users_clean u
    JOIN payments_clean p
      ON u.user_id = p.user_id
     AND p.in_users_table
     AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'
    WHERE u.signup_at + INTERVAL '7 days' <= TIMESTAMP '2026-12-10 00:00:00'
    GROUP BY u.user_id, u.device_ram_tier
)
SELECT
    first_att_ver AS app_version_at_attempt,
    device_ram_tier,
    COUNT(*) AS users_with_attempt,
    SUM(did_pay) AS users_paid,
    ROUND(100.0 * SUM(did_pay) / COUNT(*), 2) AS user_success_pct
FROM attempt_agg
GROUP BY 1, 2
ORDER BY 2, 1;


-- [Q1.6a] Mix-vs-rate decomposition (Baseline Sep 14-Oct 11 -> Recent Nov 9-Nov 29)
-- Exact identity: Total fall = Mix effect + Low-RAM rate effect + Mid/High-RAM residual.
-- Headline = average of Order A and Order B (Shapley decomposition); both orders shown as range.
WITH seg AS (
    SELECT
        CASE
            WHEN signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12' THEN 'base'
            WHEN signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30' THEN 'rec'
        END AS period,
        acquisition_channel AS ch,
        device_ram_tier AS ram,
        paid_7d
    FROM user_conversion_base
    WHERE (signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12')
       OR (signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30')
),
agg AS (
    SELECT
        ch, ram,
        COUNT(*) FILTER (WHERE period = 'base') AS nb,
        AVG(paid_7d) FILTER (WHERE period = 'base') AS rb,
        COUNT(*) FILTER (WHERE period = 'rec')  AS nr,
        AVG(paid_7d) FILTER (WHERE period = 'rec')  AS rr
    FROM seg
    GROUP BY ch, ram
),
shares AS (
    SELECT
        ch, ram,
        nb * 1.0 / SUM(nb) OVER () AS wb,
        nr * 1.0 / SUM(nr) OVER () AS wr,
        rb, rr
    FROM agg
),
orders AS (
    SELECT
        SUM(wb * rb) AS base_r,
        SUM(wr * rr) AS rec_r,
        SUM((wr - wb) * rb) AS mix_a,
        SUM(wr * (rr - rb)) FILTER (WHERE ram = 'low') AS low_a,
        SUM(wr * (rr - rb)) FILTER (WHERE ram IN ('mid', 'high')) AS mh_a,
        SUM((wr - wb) * rr) AS mix_b,
        SUM(wb * (rr - rb)) FILTER (WHERE ram = 'low') AS low_b,
        SUM(wb * (rr - rb)) FILTER (WHERE ram IN ('mid', 'high')) AS mh_b
    FROM shares
)
SELECT
    'Order A: Mix first (base rates), then Rate (recent mix)' AS method,
    ROUND(100.0 * base_r, 2) AS base_pct,
    ROUND(100.0 * rec_r, 2) AS rec_pct,
    ROUND(100.0 * (rec_r - base_r), 2) AS total_diff_pp,
    ROUND(100.0 * mix_a, 2) AS mix_effect_pp,
    ROUND(100.0 * low_a, 2) AS low_ram_rate_pp,
    ROUND(100.0 * mh_a, 2) AS mid_high_residual_pp,
    ROUND(100.0 * (mix_a + low_a + mh_a), 2) AS sum_check_pp
FROM orders
UNION ALL
SELECT
    'Order B: Rate first (base mix), then Mix (recent rates)',
    ROUND(100.0 * base_r, 2),
    ROUND(100.0 * rec_r, 2),
    ROUND(100.0 * (rec_r - base_r), 2),
    ROUND(100.0 * mix_b, 2),
    ROUND(100.0 * low_b, 2),
    ROUND(100.0 * mh_b, 2),
    ROUND(100.0 * (mix_b + low_b + mh_b), 2)
FROM orders
UNION ALL
SELECT
    'Headline: Average of Order A & Order B (Shapley)',
    ROUND(100.0 * base_r, 2),
    ROUND(100.0 * rec_r, 2),
    ROUND(100.0 * (rec_r - base_r), 2),
    ROUND(100.0 * (mix_a + mix_b) / 2.0, 2),
    ROUND(100.0 * (low_a + low_b) / 2.0, 2),
    ROUND(100.0 * (mh_a + mh_b) / 2.0, 2),
    ROUND(100.0 * ((mix_a + mix_b) + (low_a + low_b) + (mh_a + mh_b)) / 2.0, 2)
FROM orders;


-- [Q1.6b] Check Oct 12-25 spike: paid within 7d of first paywall_view (Pre-test vs Variant A vs Variant B vs Post-test)
WITH first_pv AS (
    SELECT user_id, MIN(event_ts) AS first_pv_at
    FROM events_clean
    WHERE event_name = 'paywall_view'
    GROUP BY user_id
),
first_paid AS (
    SELECT user_id, MIN(created_at_ist) AS first_paid_at
    FROM payments_clean
    WHERE in_users_table AND status IN ('success', 'refunded')
    GROUP BY user_id
)
SELECT
    CASE
        WHEN pv.first_pv_at < TIMESTAMP '2026-10-12' THEN '1_pre_test (Sep 10-Oct 11)'
        WHEN pv.first_pv_at < TIMESTAMP '2026-11-02' AND t.variant = 'A' THEN '2_test_A (Oct 12-Nov 1)'
        WHEN pv.first_pv_at < TIMESTAMP '2026-11-02' AND t.variant = 'B' THEN '2_test_B (Oct 12-Nov 1)'
        WHEN pv.first_pv_at < TIMESTAMP '2026-11-02' THEN '2_test_excluded_dup'
        ELSE '3_post_test (Nov 2-Dec 2)'
    END AS cohort_group,
    COUNT(*) AS paywall_viewers,
    COUNT(*) FILTER (WHERE fp.first_paid_at <= pv.first_pv_at + INTERVAL '7 days') AS paid_7d_after_pv,
    ROUND(100.0 * COUNT(*) FILTER (WHERE fp.first_paid_at <= pv.first_pv_at + INTERVAL '7 days') / COUNT(*), 2) AS paid_7d_pct
FROM first_pv pv
LEFT JOIN paywall_clean t ON pv.user_id = t.user_id
LEFT JOIN first_paid fp ON pv.user_id = fp.user_id
WHERE pv.first_pv_at + INTERVAL '7 days' <= TIMESTAMP '2026-12-10 00:00:00'
GROUP BY 1
ORDER BY 1;


-- [Q1.6c] Check for hidden within-segment drops on Mid+High RAM by campaign (with 95% CI)
WITH agg AS (
    SELECT
        campaign_id,
        COUNT(*) FILTER (WHERE signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12') AS nb,
        SUM(paid_7d) FILTER (WHERE signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12') AS xb,
        COUNT(*) FILTER (WHERE signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30') AS nr,
        SUM(paid_7d) FILTER (WHERE signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30') AS xr
    FROM user_conversion_base
    WHERE device_ram_tier IN ('mid', 'high')
    GROUP BY campaign_id
),
rates AS (
    SELECT *, xb * 1.0 / nb AS pb, xr * 1.0 / nr AS pr FROM agg
)
SELECT
    campaign_id,
    nb AS base_n,
    ROUND(100.0 * pb, 2) AS base_pct,
    nr AS rec_n,
    ROUND(100.0 * pr, 2) AS rec_pct,
    ROUND(100.0 * (pr - pb), 2) AS diff_pp,
    ROUND(100.0 * (pr - pb - 1.96 * SQRT(pb * (1 - pb) / nb + pr * (1 - pr) / nr)), 2) AS ci95_low_pp,
    ROUND(100.0 * (pr - pb + 1.96 * SQRT(pb * (1 - pb) / nb + pr * (1 - pr) / nr)), 2) AS ci95_high_pp
FROM rates
ORDER BY campaign_id;


-- [Q1.6d] Weekly signups and 7-day paid users: influencer vs non-influencer (Baseline vs Recent)
WITH base AS (
    SELECT
        CASE
            WHEN signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12' THEN 'Baseline (Sep 14-Oct 11)'
            WHEN signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30' THEN 'Recent (Nov 9-Nov 29)'
        END AS period,
        CASE
            WHEN signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12' THEN 4
            WHEN signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30' THEN 3
        END AS num_weeks,
        CASE WHEN acquisition_channel = 'influencer' THEN 'influencer' ELSE 'non_influencer' END AS channel_group,
        paid_7d
    FROM user_conversion_base
    WHERE (signup_at >= TIMESTAMP '2026-09-14' AND signup_at < TIMESTAMP '2026-10-12')
       OR (signup_at >= TIMESTAMP '2026-11-09' AND signup_at < TIMESTAMP '2026-11-30')
)
SELECT
    period,
    channel_group,
    MAX(num_weeks) AS weeks,
    COUNT(*) AS total_signups,
    ROUND(COUNT(*) * 1.0 / MAX(num_weeks), 1) AS signups_per_wk,
    SUM(paid_7d) AS total_paid_7d,
    ROUND(SUM(paid_7d) * 1.0 / MAX(num_weeks), 1) AS paid_7d_per_wk,
    ROUND(100.0 * AVG(paid_7d), 2) AS conv_7d_pct
FROM base
GROUP BY period, channel_group
ORDER BY period, channel_group;


-- [Q1.7a] Same-dates comparison: app 6.2 vs 6.1 over Nov 9 - Dec 9 IST, stratified by RAM tier (cohort payments)
SELECT
    u.device_ram_tier,
    p.app_version,
    COUNT(*) AS attempts,
    COUNT(*) FILTER (WHERE p.status IN ('success', 'refunded')) AS went_through,
    ROUND(100.0 * COUNT(*) FILTER (WHERE p.status IN ('success', 'refunded')) / COUNT(*), 2) AS attempt_success_pct,
    COUNT(*) FILTER (WHERE p.status = 'refunded') AS refunded,
    ROUND(100.0 * COUNT(*) FILTER (WHERE p.status = 'refunded') / NULLIF(COUNT(*) FILTER (WHERE p.status IN ('success', 'refunded')), 0), 2) AS refund_pct
FROM payments_clean p
JOIN users_clean u ON p.user_id = u.user_id
WHERE p.in_users_table
  AND p.created_at_ist >= TIMESTAMP '2026-11-09 00:00:00'
GROUP BY u.device_ram_tier, p.app_version
ORDER BY u.device_ram_tier, p.app_version;


-- [Q1.7b] Low-RAM only, week by week (Nov 9 - Dec 9 IST): confirm 6.2 vs 6.1 gap holds every single week
SELECT
    DATE_TRUNC('week', p.created_at_ist)::DATE AS payment_week,
    p.app_version,
    COUNT(*) AS attempts,
    COUNT(*) FILTER (WHERE p.status IN ('success', 'refunded')) AS went_through,
    ROUND(100.0 * COUNT(*) FILTER (WHERE p.status IN ('success', 'refunded')) / COUNT(*), 1) AS attempt_success_pct
FROM payments_clean p
JOIN users_clean u ON p.user_id = u.user_id
WHERE p.in_users_table
  AND u.device_ram_tier = 'low'
  AND p.created_at_ist >= TIMESTAMP '2026-11-09 00:00:00'
GROUP BY 1, 2
ORDER BY 1, 2;


-- [Q1.8] Estimated weekly paid users & net revenue recovered if v6.2 low-RAM returns to v6.1 success rate
-- Primary basis: signups with a FULL 7-day window (2 complete weeks Nov 16 - Nov 29, plus Nov 23 steady week alone).
-- Reconciliation basis: payment-week totals across ALL cohort ages (Nov 23 - Dec 6; includes days 8-30+ payers).
WITH cohort_7d_attempts AS (
    SELECT
        u.user_id,
        DATE_TRUNC('week', u.signup_at)::DATE AS signup_wk,
        MIN(p.app_version) AS app_version,
        MAX(CASE WHEN p.status IN ('success', 'refunded') THEN 1 ELSE 0 END) AS paid_7d
    FROM users_clean u
    JOIN payments_clean p
      ON u.user_id = p.user_id
     AND p.in_users_table
     AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'
    WHERE u.device_ram_tier = 'low'
      AND u.signup_at >= TIMESTAMP '2026-11-09 00:00:00'
      AND u.signup_at + INTERVAL '7 days' <= TIMESTAMP '2026-12-10 00:00:00'
    GROUP BY u.user_id, DATE_TRUNC('week', u.signup_at)::DATE
),
v61_7d_ref AS (
    SELECT
        COUNT(*) AS v61_users,
        SUM(paid_7d) AS v61_paid,
        AVG(paid_7d) AS v61_rate
    FROM cohort_7d_attempts
    WHERE app_version = '6.1'
),
pay_wk_users AS (
    SELECT
        DATE_TRUNC('week', p.created_at_ist)::DATE AS pay_wk,
        p.user_id,
        MIN(p.app_version) AS app_version,
        MAX(CASE WHEN p.status IN ('success', 'refunded') THEN 1 ELSE 0 END) AS paid
    FROM payments_clean p
    JOIN users_clean u ON p.user_id = u.user_id
    WHERE p.in_users_table
      AND u.device_ram_tier = 'low'
      AND p.created_at_ist >= TIMESTAMP '2026-11-23 00:00:00'
      AND p.created_at_ist < TIMESTAMP '2026-12-07 00:00:00'
    GROUP BY 1, 2
),
v61_paywk_ref AS (
    SELECT AVG(paid) AS v61_paywk_rate
    FROM (
        SELECT p.user_id, MAX(CASE WHEN p.status IN ('success', 'refunded') THEN 1 ELSE 0 END) AS paid
        FROM payments_clean p
        JOIN users_clean u ON p.user_id = u.user_id
        WHERE p.in_users_table
          AND u.device_ram_tier = 'low'
          AND p.app_version = '6.1'
          AND p.created_at_ist >= TIMESTAMP '2026-11-09 00:00:00'
        GROUP BY p.user_id
    )
),
rev_ref AS (
    -- Average net revenue per cohort paid user (all statuses in cohort: success / (success + refunded) * avg success amount)
    SELECT
        SUM(amount_inr) FILTER (WHERE status = 'success') * 1.0
        / COUNT(DISTINCT user_id) FILTER (WHERE status IN ('success', 'refunded')) AS net_rev_per_paid_user
    FROM payments_clean
    WHERE in_users_table
),
summary_rows AS (
    -- 1. Full 7d signup cohort: Nov 16 - Nov 29 (2 complete weeks)
    SELECT
        '7d signup cohort (Nov 16-Nov 29, 2 full wks)' AS basis,
        COUNT(*) AS total_attempt_users,
        2.0 AS weeks,
        SUM(paid_7d) AS total_paid,
        AVG(paid_7d) AS v62_rate,
        MAX(r.v61_rate) AS v61_ref_rate
    FROM cohort_7d_attempts, v61_7d_ref r
    WHERE app_version = '6.2'
      AND signup_wk IN (DATE '2026-11-16', DATE '2026-11-23')
    UNION ALL
    -- 2. Full 7d signup cohort: Nov 23 week alone (peak rollout ~92% v6.2)
    SELECT
        '7d signup cohort (Nov 23 wk alone, 1 full wk)',
        COUNT(*),
        1.0,
        SUM(paid_7d),
        AVG(paid_7d),
        MAX(r.v61_rate)
    FROM cohort_7d_attempts, v61_7d_ref r
    WHERE app_version = '6.2'
      AND signup_wk = DATE '2026-11-23'
    UNION ALL
    -- 3. Payment-week basis (ALL cohort ages, Nov 23 - Dec 6; 28 users tried both 6.1 & 6.2 in same week, assigned to 6.1 by MIN)
    SELECT
        'Payment-week all ages (Nov 23 & Nov 30 wks, avg/wk)',
        COUNT(*),
        2.0,
        SUM(paid),
        AVG(paid),
        MAX(r.v61_paywk_rate)
    FROM pay_wk_users, v61_paywk_ref r
    WHERE app_version = '6.2'
)
SELECT
    s.basis,
    s.total_attempt_users,
    s.weeks,
    ROUND(s.total_attempt_users / s.weeks, 1) AS attempt_users_per_wk,
    ROUND(s.total_paid / s.weeks, 1) AS current_paid_per_wk,
    ROUND(100.0 * s.v62_rate, 2) AS v62_rate_pct,
    ROUND(100.0 * s.v61_ref_rate, 2) AS v61_ref_rate_pct,
    ROUND((s.total_attempt_users / s.weeks) * (s.v61_ref_rate - s.v62_rate), 1) AS recovered_paid_users_per_wk,
    ROUND(rv.net_rev_per_paid_user, 2) AS net_rev_per_paid_user_inr,
    ROUND((s.total_attempt_users / s.weeks) * (s.v61_ref_rate - s.v62_rate) * rv.net_rev_per_paid_user, 0) AS est_net_rev_per_wk_inr
FROM summary_rows s
CROSS JOIN rev_ref rv;

-- [Q1.8b] Show weekly breakdown behind [Q1.8] (so every week's count is directly visible)
WITH cohort_7d_attempts AS (
    SELECT
        u.user_id,
        DATE_TRUNC('week', u.signup_at)::DATE AS wk,
        MIN(p.app_version) AS app_version,
        MAX(CASE WHEN p.status IN ('success', 'refunded') THEN 1 ELSE 0 END) AS paid_7d
    FROM users_clean u
    JOIN payments_clean p
      ON u.user_id = p.user_id
     AND p.in_users_table
     AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'
    WHERE u.device_ram_tier = 'low'
      AND u.signup_at >= TIMESTAMP '2026-11-09 00:00:00'
      AND u.signup_at + INTERVAL '7 days' <= TIMESTAMP '2026-12-10 00:00:00'
    GROUP BY 1, 2
)
SELECT
    '7d_signup_wk' AS type,
    wk,
    app_version,
    COUNT(*) AS users_attempting,
    SUM(paid_7d) AS users_paid,
    ROUND(100.0 * AVG(paid_7d), 2) AS success_pct
FROM cohort_7d_attempts
GROUP BY 1, 2, 3
UNION ALL
SELECT
    'payment_wk_all_ages',
    DATE_TRUNC('week', p.created_at_ist)::DATE AS wk,
    p.app_version,
    COUNT(DISTINCT p.user_id) AS users_attempting,
    COUNT(DISTINCT p.user_id) FILTER (WHERE p.status IN ('success', 'refunded')) AS users_paid,
    ROUND(100.0 * COUNT(DISTINCT p.user_id) FILTER (WHERE p.status IN ('success', 'refunded')) / COUNT(DISTINCT p.user_id), 2) AS success_pct
FROM payments_clean p
JOIN users_clean u ON p.user_id = u.user_id
WHERE p.in_users_table
  AND u.device_ram_tier = 'low'
  AND p.created_at_ist >= TIMESTAMP '2026-11-09 00:00:00'
GROUP BY 1, 2, 3
ORDER BY 1, 2, 3;


-- =============================================================================
-- QUESTION 2: MARKETING (12 points) — clean views & matching date ranges
-- Spend starts Sep 1; users start Sep 10. All ratios use matching dates only:
--   CPS:     2026-09-10 to 2026-12-09 (91 days)
--   7-day:   2026-09-10 to 2026-12-02 (84 days; full 7d window)
--   30-day:  2026-09-10 to 2026-11-09 (61 days; full 30d window)
-- =============================================================================

-- [Q2.0] Fact-check Marketing Manager's claim ("Influencer ₹6, Meta ₹47")
SELECT
    channel,
    ROUND(SUM(raw_spend_inr) / SUM(platform_installs), 2) AS raw_platform_cpi,
    ROUND(SUM(spend_inr) / SUM(platform_installs), 2) AS clean_platform_cpi,
    ROUND(SUM(raw_spend_inr) - SUM(spend_inr), 2) AS spend_bug_removed_inr
FROM marketing_clean
GROUP BY channel
ORDER BY channel;


-- [Q2.1a] Per channel: spend, actual signups, CPS, 7d & 30d paid users, CAC, net rev per ₹1 spent (ROAS)
WITH user_pay AS (
    SELECT
        u.user_id,
        CAST(u.signup_at AS DATE) AS signup_dt,
        u.acquisition_channel AS channel,
        COALESCE(u.campaign_id, 'organic') AS campaign_id,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS paid_7d,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS paid_30d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'), 0) AS net_rev_7d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '30 days'), 0) AS net_rev_30d
    FROM users_clean u
    LEFT JOIN payments_clean p
      ON u.user_id = p.user_id
     AND p.in_users_table
    GROUP BY 1, 2, 3, 4
),
ch_users AS (
    SELECT
        channel,
        COUNT(*) AS signups_all,
        COUNT(*) FILTER (WHERE signup_dt <= DATE '2026-12-02') AS signups_7d,
        SUM(paid_7d) FILTER (WHERE signup_dt <= DATE '2026-12-02') AS paid_7d,
        SUM(net_rev_7d) FILTER (WHERE signup_dt <= DATE '2026-12-02') AS net_rev_7d,
        COUNT(*) FILTER (WHERE signup_dt <= DATE '2026-11-09') AS signups_30d,
        SUM(paid_30d) FILTER (WHERE signup_dt <= DATE '2026-11-09') AS paid_30d,
        SUM(net_rev_30d) FILTER (WHERE signup_dt <= DATE '2026-11-09') AS net_rev_30d
    FROM user_pay
    GROUP BY channel
),
ch_spend AS (
    SELECT
        channel,
        SUM(spend_inr) FILTER (WHERE date >= DATE '2026-09-10') AS spend_all,
        SUM(spend_inr) FILTER (WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-12-02') AS spend_7d,
        SUM(spend_inr) FILTER (WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-11-09') AS spend_30d
    FROM marketing_clean
    GROUP BY channel
)
SELECT
    u.channel,
    ROUND(s.spend_all, 0) AS spend_91d,
    u.signups_all,
    ROUND(s.spend_all / u.signups_all, 2) AS cost_per_signup,
    u.paid_7d,
    ROUND(s.spend_7d / NULLIF(u.paid_7d, 0), 2) AS cac_7d,
    ROUND(u.net_rev_7d / NULLIF(s.spend_7d, 0), 2) AS roas_7d,
    u.paid_30d,
    ROUND(s.spend_30d / NULLIF(u.paid_30d, 0), 2) AS cac_30d,
    ROUND(u.net_rev_30d / NULLIF(s.spend_30d, 0), 2) AS roas_30d
FROM ch_users u
LEFT JOIN ch_spend s ON u.channel = s.channel
ORDER BY roas_30d DESC NULLS LAST;


-- [Q2.1b] Per campaign: spend, actual signups, CPS, 7d & 30d paid users, CAC, net rev per ₹1 spent (ROAS)
WITH user_pay AS (
    SELECT
        u.user_id,
        CAST(u.signup_at AS DATE) AS signup_dt,
        u.acquisition_channel AS channel,
        COALESCE(u.campaign_id, 'organic') AS campaign_id,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS paid_7d,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS paid_30d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'), 0) AS net_rev_7d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '30 days'), 0) AS net_rev_30d
    FROM users_clean u
    LEFT JOIN payments_clean p
      ON u.user_id = p.user_id
     AND p.in_users_table
    GROUP BY 1, 2, 3, 4
),
camp_users AS (
    SELECT
        channel,
        campaign_id,
        COUNT(*) AS signups_all,
        COUNT(*) FILTER (WHERE signup_dt <= DATE '2026-12-02') AS signups_7d,
        SUM(paid_7d) FILTER (WHERE signup_dt <= DATE '2026-12-02') AS paid_7d,
        SUM(net_rev_7d) FILTER (WHERE signup_dt <= DATE '2026-12-02') AS net_rev_7d,
        COUNT(*) FILTER (WHERE signup_dt <= DATE '2026-11-09') AS signups_30d,
        SUM(paid_30d) FILTER (WHERE signup_dt <= DATE '2026-11-09') AS paid_30d,
        SUM(net_rev_30d) FILTER (WHERE signup_dt <= DATE '2026-11-09') AS net_rev_30d
    FROM user_pay
    GROUP BY 1, 2
),
camp_spend AS (
    SELECT
        campaign_id,
        SUM(spend_inr) FILTER (WHERE date >= DATE '2026-09-10') AS spend_all,
        SUM(spend_inr) FILTER (WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-12-02') AS spend_7d,
        SUM(spend_inr) FILTER (WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-11-09') AS spend_30d
    FROM marketing_clean
    GROUP BY campaign_id
)
SELECT
    u.channel,
    u.campaign_id,
    ROUND(s.spend_all, 0) AS spend_91d,
    u.signups_all,
    ROUND(s.spend_all / u.signups_all, 2) AS cost_per_signup,
    ROUND(s.spend_7d, 0) AS spend_7d,
    u.paid_7d,
    ROUND(100.0 * u.paid_7d / u.signups_7d, 2) AS conv_7d_pct,
    ROUND(s.spend_7d / NULLIF(u.paid_7d, 0), 2) AS cac_7d,
    ROUND(u.net_rev_7d / NULLIF(s.spend_7d, 0), 2) AS roas_7d,
    ROUND(s.spend_30d, 0) AS spend_30d,
    u.paid_30d,
    ROUND(100.0 * u.paid_30d / u.signups_30d, 2) AS conv_30d_pct,
    ROUND(s.spend_30d / NULLIF(u.paid_30d, 0), 2) AS cac_30d,
    ROUND(u.net_rev_30d / NULLIF(s.spend_30d, 0), 2) AS roas_30d
FROM camp_users u
LEFT JOIN camp_spend s ON u.campaign_id = s.campaign_id
ORDER BY roas_30d DESC NULLS LAST;


-- [Q2.2a] Before 9 Nov (clean pre-6.2: Sep 10-Nov 1) vs After 9 Nov (Nov 9-Dec 2), 7-day window
-- Note: Nov 2-Nov 8 signups overlap v6.2 inside their 7-day window, so excluded from this clean split.
WITH user_7d AS (
    SELECT
        COALESCE(u.campaign_id, 'organic') AS campaign_id,
        CASE
            WHEN u.signup_at < TIMESTAMP '2026-11-02' THEN '1_pre_62 (Sep 10-Nov 1)'
            WHEN u.signup_at >= TIMESTAMP '2026-11-09' AND u.signup_at < TIMESTAMP '2026-12-03' THEN '2_post_62 (Nov 9-Dec 2)'
        END AS period,
        u.user_id,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS paid_7d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'), 0) AS net_rev_7d
    FROM users_clean u
    LEFT JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table
    GROUP BY 1, 2, 3
),
ua AS (
    SELECT campaign_id, period, COUNT(*) AS signups, SUM(paid_7d) AS paid_7d, SUM(net_rev_7d) AS net_rev_7d
    FROM user_7d WHERE period IS NOT NULL GROUP BY 1, 2
),
sp AS (
    SELECT
        campaign_id,
        CASE
            WHEN date < DATE '2026-11-02' THEN '1_pre_62 (Sep 10-Nov 1)'
            WHEN date >= DATE '2026-11-09' AND date <= DATE '2026-12-02' THEN '2_post_62 (Nov 9-Dec 2)'
        END AS period,
        SUM(spend_inr) AS spend
    FROM marketing_clean
    WHERE date >= DATE '2026-09-10' AND date <= DATE '2026-12-02'
    GROUP BY 1, 2
)
SELECT
    ua.campaign_id,
    ua.period,
    ROUND(sp.spend, 0) AS spend,
    ua.signups,
    ua.paid_7d,
    ROUND(100.0 * ua.paid_7d / ua.signups, 2) AS conv_7d_pct,
    ROUND(sp.spend / NULLIF(ua.paid_7d, 0), 2) AS cac_7d,
    ROUND(ua.net_rev_7d / NULLIF(sp.spend, 0), 2) AS roas_7d
FROM ua
LEFT JOIN sp ON ua.campaign_id = sp.campaign_id AND ua.period = sp.period
ORDER BY ua.campaign_id, ua.period;


-- [Q2.2b] Before vs After 9 Nov split by RAM tier (7-day conversion % per campaign — proves drop is low-RAM only)
WITH fp AS (
    SELECT user_id, MIN(created_at_ist) AS first_paid_at
    FROM payments_clean WHERE in_users_table AND status IN ('success', 'refunded')
    GROUP BY user_id
)
SELECT
    COALESCE(u.campaign_id, 'organic') AS campaign_id,
    u.device_ram_tier,
    COUNT(*) FILTER (WHERE u.signup_at < TIMESTAMP '2026-11-02') AS pre_signups,
    ROUND(100.0 * AVG(CASE WHEN fp.first_paid_at <= u.signup_at + INTERVAL '7 days' THEN 1.0 ELSE 0.0 END)
          FILTER (WHERE u.signup_at < TIMESTAMP '2026-11-02'), 2) AS pre_c7d_pct,
    COUNT(*) FILTER (WHERE u.signup_at >= TIMESTAMP '2026-11-09' AND u.signup_at < TIMESTAMP '2026-12-03') AS post_signups,
    ROUND(100.0 * AVG(CASE WHEN fp.first_paid_at <= u.signup_at + INTERVAL '7 days' THEN 1.0 ELSE 0.0 END)
          FILTER (WHERE u.signup_at >= TIMESTAMP '2026-11-09' AND u.signup_at < TIMESTAMP '2026-12-03'), 2) AS post_c7d_pct,
    ROUND(100.0 * (
        AVG(CASE WHEN fp.first_paid_at <= u.signup_at + INTERVAL '7 days' THEN 1.0 ELSE 0.0 END)
            FILTER (WHERE u.signup_at >= TIMESTAMP '2026-11-09' AND u.signup_at < TIMESTAMP '2026-12-03')
        - AVG(CASE WHEN fp.first_paid_at <= u.signup_at + INTERVAL '7 days' THEN 1.0 ELSE 0.0 END)
            FILTER (WHERE u.signup_at < TIMESTAMP '2026-11-02')
    ), 2) AS diff_pp
FROM users_clean u
LEFT JOIN fp ON u.user_id = fp.user_id
GROUP BY 1, 2
ORDER BY 1, 2;


-- [Q2.3] Influencer (INF_REELS) before vs after Oct 28 scale-up (7-day window, matching dates)
WITH inf_users AS (
    SELECT
        u.user_id,
        CASE WHEN u.signup_at < TIMESTAMP '2026-10-28' THEN '1_pre_scale (Sep 10-Oct 27)'
             ELSE '2_post_scale (Oct 28-Dec 2)' END AS period,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS paid_7d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'), 0) AS net_rev_7d
    FROM users_clean u
    LEFT JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table
    WHERE u.campaign_id = 'INF_REELS'
      AND u.signup_at < TIMESTAMP '2026-12-03'
    GROUP BY 1, 2
),
ua AS (
    SELECT period, COUNT(*) AS signups, SUM(paid_7d) AS paid_7d, SUM(net_rev_7d) AS net_rev_7d
    FROM inf_users GROUP BY 1
),
sp AS (
    SELECT
        CASE WHEN date < DATE '2026-10-28' THEN '1_pre_scale (Sep 10-Oct 27)'
             ELSE '2_post_scale (Oct 28-Dec 2)' END AS period,
        COUNT(*) AS days,
        SUM(spend_inr) AS spend
    FROM marketing_clean
    WHERE campaign_id = 'INF_REELS'
      AND date BETWEEN DATE '2026-09-10' AND DATE '2026-12-02'
    GROUP BY 1
)
SELECT
    ua.period,
    sp.days,
    ROUND(sp.spend, 2) AS spend,
    ROUND(sp.spend / sp.days, 2) AS spend_per_day,
    ua.signups,
    ROUND(sp.spend / ua.signups, 2) AS cost_per_signup,
    ua.paid_7d,
    ROUND(100.0 * ua.paid_7d / ua.signups, 2) AS conv_7d_pct,
    ROUND(sp.spend / NULLIF(ua.paid_7d, 0), 2) AS cac_7d,
    ROUND(ua.net_rev_7d / NULLIF(sp.spend, 0), 2) AS roas_7d
FROM ua
JOIN sp ON ua.period = sp.period
ORDER BY ua.period;


-- [Q2.4] Meta M_BUYER vs M_SELLER head-to-head (30-day cohort + plan mix + 95% CI on 30d conv diff)
WITH u30 AS (
    SELECT
        u.user_id,
        u.campaign_id,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS paid_30d,
        MIN(p.plan) FILTER (WHERE p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '30 days') AS plan_30d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '30 days'), 0) AS net_rev_30d
    FROM users_clean u
    LEFT JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table
    WHERE u.acquisition_channel = 'meta'
      AND u.signup_at < TIMESTAMP '2026-11-10'
    GROUP BY 1, 2
),
sp AS (
    SELECT campaign_id, SUM(spend_inr) AS spend_30d
    FROM marketing_clean
    WHERE channel = 'meta' AND date BETWEEN DATE '2026-09-10' AND DATE '2026-11-09'
    GROUP BY campaign_id
)
SELECT
    u.campaign_id,
    ROUND(sp.spend_30d, 0) AS spend_30d,
    COUNT(*) AS signups_30d,
    ROUND(sp.spend_30d / COUNT(*), 2) AS cost_per_signup_30d,
    SUM(u.paid_30d) AS paid_30d,
    ROUND(100.0 * AVG(u.paid_30d), 2) AS conv_30d_pct,
    ROUND(sp.spend_30d / SUM(u.paid_30d), 2) AS cac_30d,
    ROUND(SUM(u.net_rev_30d) / SUM(u.paid_30d), 2) AS avg_net_rev_per_paid_30d,
    ROUND(100.0 * COUNT(*) FILTER (WHERE u.plan_30d = '12_month') / SUM(u.paid_30d), 1) AS pct_12m_plan,
    ROUND(SUM(u.net_rev_30d) / sp.spend_30d, 2) AS roas_30d
FROM u30 u
JOIN sp ON u.campaign_id = sp.campaign_id
GROUP BY u.campaign_id, sp.spend_30d
ORDER BY u.campaign_id;


-- [Q2.5] Proposed split of extra ₹3,00,000/month starting 1 Jan 2027
-- Note: 30-day CAC (Sep 10 - Nov 9) mostly reflects signups BEFORE the 9 Nov v6.2 bug (post-9 Nov 7d CAC shown beside it).
-- Non-influencer spend nearly doubles, so optimistic = +20% CAC, cautious = +50% CAC (0 guaranteed from test budget).
WITH cac_ref AS (
    SELECT
        u.campaign_id,
        m.spend_30d / u.paid_30d AS cac_30d,
        p7.spend_post / p7.paid_post AS post_nov9_cac_7d
    FROM (
        SELECT
            u.campaign_id,
            COUNT(DISTINCT u.user_id) FILTER (WHERE p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '30 days') AS paid_30d
        FROM users_clean u
        LEFT JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table
        WHERE u.signup_at < TIMESTAMP '2026-11-10'
          AND u.campaign_id IS NOT NULL
        GROUP BY 1
    ) u
    JOIN (
        SELECT campaign_id, SUM(spend_inr) AS spend_30d
        FROM marketing_clean
        WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-11-09'
        GROUP BY campaign_id
    ) m ON u.campaign_id = m.campaign_id
    JOIN (
        SELECT
            u.campaign_id,
            COUNT(DISTINCT u.user_id) FILTER (WHERE p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '7 days') AS paid_post,
            (SELECT SUM(spend_inr) FROM marketing_clean mc WHERE mc.campaign_id = u.campaign_id AND mc.date BETWEEN DATE '2026-11-09' AND DATE '2026-12-02') AS spend_post
        FROM users_clean u
        LEFT JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table
        WHERE u.signup_at >= TIMESTAMP '2026-11-09' AND u.signup_at < TIMESTAMP '2026-12-03'
          AND u.campaign_id IS NOT NULL
        GROUP BY u.campaign_id
    ) p7 ON u.campaign_id = p7.campaign_id
),
plan AS (
    SELECT * FROM (VALUES
        ('M_BUYER',     110000.0, 'Highest paid-ad rev/₹1 (2.28), lowest CPS'),
        ('G_UAC_2',      90000.0, 'Tied lowest paid-ad 30d CAC (202.34)'),
        ('G_UAC_1',      50000.0, 'Strong rev/₹1 (2.10), moderate scale'),
        ('M_SELLER',     25000.0, 'Rev/₹1 = 1.92; keeps seller supply'),
        ('REF_IN_APP',   10000.0, 'Step-1 raise (+47% vs ~21k/mo); highest rev/₹1 (5.30)'),
        ('TEST_BUDGET',  15000.0, 'Test new high-intent creatives (₹0 extra to INF_REELS)')
    ) t(campaign_id, extra_budget_inr, rationale)
)
SELECT
    p.campaign_id,
    CAST(p.extra_budget_inr AS BIGINT) AS extra_budget_inr,
    ROUND(100.0 * p.extra_budget_inr / 300000.0, 1) AS share_pct,
    ROUND(c.cac_30d, 2) AS pre_bug_cac_30d,
    ROUND(c.post_nov9_cac_7d, 2) AS post_nov9_cac_7d,
    CASE WHEN p.campaign_id = 'TEST_BUDGET' THEN 0
         ELSE ROUND(p.extra_budget_inr / (c.cac_30d * 1.50), 0) END AS est_paid_cautious_plus50,
    CASE WHEN p.campaign_id = 'TEST_BUDGET'
         THEN ROUND(p.extra_budget_inr / ((SELECT cac_30d FROM cac_ref WHERE campaign_id = 'INF_REELS') * 1.20), 0)
         ELSE ROUND(p.extra_budget_inr / (c.cac_30d * 1.20), 0) END AS est_paid_optimistic_plus20,
    p.rationale
FROM plan p
LEFT JOIN cac_ref c ON p.campaign_id = c.campaign_id
ORDER BY p.extra_budget_inr DESC;


-- [Q2.5b] Totals for proposed ₹3 lakh split (cautious +50% CAC vs optimistic +20% CAC)
WITH cac_ref AS (
    SELECT
        u.campaign_id,
        m.spend_30d / u.paid_30d AS cac_30d
    FROM (
        SELECT
            u.campaign_id,
            COUNT(DISTINCT u.user_id) FILTER (WHERE p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '30 days') AS paid_30d
        FROM users_clean u
        LEFT JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table
        WHERE u.signup_at < TIMESTAMP '2026-11-10' AND u.campaign_id IS NOT NULL
        GROUP BY 1
    ) u
    JOIN (
        SELECT campaign_id, SUM(spend_inr) AS spend_30d
        FROM marketing_clean WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-11-09' GROUP BY 1
    ) m ON u.campaign_id = m.campaign_id
),
plan AS (
    SELECT * FROM (VALUES
        ('M_BUYER',     110000.0),
        ('G_UAC_2',      90000.0),
        ('G_UAC_1',      50000.0),
        ('M_SELLER',     25000.0),
        ('REF_IN_APP',   10000.0),
        ('TEST_BUDGET',  15000.0)
    ) t(campaign_id, extra_budget_inr)
),
totals AS (
    SELECT
        SUM(p.extra_budget_inr) AS budget,
        SUM(CASE WHEN p.campaign_id = 'TEST_BUDGET' THEN 0 ELSE p.extra_budget_inr / (c.cac_30d * 1.50) END) AS paid_cautious,
        SUM(CASE WHEN p.campaign_id = 'TEST_BUDGET' THEN p.extra_budget_inr / ((SELECT cac_30d FROM cac_ref WHERE campaign_id = 'INF_REELS') * 1.20) ELSE p.extra_budget_inr / (c.cac_30d * 1.20) END) AS paid_optimistic
    FROM plan p
    LEFT JOIN cac_ref c ON p.campaign_id = c.campaign_id
)
SELECT
    CAST(budget AS BIGINT) AS total_extra_budget_inr,
    ROUND(paid_cautious, 0) AS total_paid_cautious_plus50,
    ROUND(paid_optimistic, 0) AS total_paid_optimistic_plus20,
    ROUND(budget / paid_cautious, 2) AS blended_cac_cautious,
    ROUND(budget / paid_optimistic, 2) AS blended_cac_optimistic
FROM totals;


-- [Q2.5c] Non-influencer monthly spend scale check (shows why +20% to +50% CAC applies)
WITH last30 AS (
    SELECT
        SUM(spend_inr) FILTER (WHERE channel <> 'influencer') AS non_inf_last_30d,
        SUM(spend_inr) FILTER (WHERE channel = 'influencer')  AS inf_last_30d
    FROM marketing_clean
    WHERE date BETWEEN DATE '2026-11-10' AND DATE '2026-12-09'
)
SELECT
    ROUND(non_inf_last_30d, 0) AS non_inf_current_30d_inr,
    285000 AS extra_to_non_inf_inr,
    ROUND(non_inf_last_30d + 285000, 0) AS new_non_inf_30d_inr,
    ROUND((non_inf_last_30d + 285000) / non_inf_last_30d, 2) AS non_inf_scale_factor,
    ROUND(inf_last_30d, 0) AS inf_current_30d_inr
FROM last30;


-- [Q2.6] Current last-30-day spend pace (Nov 10 - Dec 9) for scale context
SELECT
    channel,
    campaign_id,
    CAST(ROUND(SUM(spend_inr), 0) AS BIGINT) AS spend_last_30d_inr
FROM marketing_clean
WHERE date BETWEEN DATE '2026-11-10' AND DATE '2026-12-09'
GROUP BY 1, 2
ORDER BY 3 DESC;


-- =============================================================================
-- QUESTION 3: PAYWALL TEST (13 points)
-- Main: paywall_clean (5,950 users; excludes 20 internal + 70 cross-over users)
-- Sensitivity: paywall_first_assignment (6,020 users; keeps first row of 70 cross-overs)
-- Note: Latest assignment is 2026-11-01 23:57:13 IST, so 100% of users have a FULL 30-day window as of 2026-12-09.
-- =============================================================================

-- [Q3.0 Helper View] One row per paywall user (MAIN) with 7d & 30d outcomes (non-payers = 0)
CREATE OR REPLACE VIEW paywall_outcomes_main AS
WITH pay_in_win AS (
    SELECT
        t.user_id,
        t.variant,
        t.assigned_at,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS paid_7d,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS paid_30d,
        MAX(CASE WHEN p.status = 'refunded' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS refunded_7d,
        MAX(CASE WHEN p.status = 'refunded' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS refunded_30d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '7 days'), 0) AS net_rev_7d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days'), 0) AS net_rev_30d,
        MIN(p.plan) FILTER (WHERE p.status IN ('success', 'refunded') AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '7 days') AS plan_7d,
        MIN(p.plan) FILTER (WHERE p.status IN ('success', 'refunded') AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days') AS plan_30d,
        MAX(CASE WHEN p.app_version = '6.2' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS hit_v62_pay_30d
    FROM paywall_clean t
    LEFT JOIN payments_clean p
      ON t.user_id = p.user_id
     AND p.in_users_table
    GROUP BY t.user_id, t.variant, t.assigned_at
)
SELECT
    w.*,
    u.device_ram_tier,
    u.acquisition_channel,
    u.state,
    EPOCH(TIMESTAMP '2026-12-10 00:00:00' - w.assigned_at) / 86400.0 AS obs_days
FROM pay_in_win w
JOIN users_clean u ON w.user_id = u.user_id;


-- [Q3.0b Helper View] One row per paywall user (SENSITIVITY: keep first assignment of 70 cross-overs)
CREATE OR REPLACE VIEW paywall_outcomes_sens AS
WITH pay_in_win AS (
    SELECT
        t.user_id,
        t.variant,
        t.assigned_at,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '7 days' THEN 1 ELSE 0 END) AS paid_7d,
        MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS paid_30d,
        MAX(CASE WHEN p.status = 'refunded' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS refunded_30d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '7 days'), 0) AS net_rev_7d,
        COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist >= t.assigned_at AND p.created_at_ist <= t.assigned_at + INTERVAL '30 days'), 0) AS net_rev_30d
    FROM paywall_first_assignment t
    LEFT JOIN payments_clean p
      ON t.user_id = p.user_id
     AND p.in_users_table
    GROUP BY t.user_id, t.variant, t.assigned_at
)
SELECT w.*, u.device_ram_tier, u.acquisition_channel
FROM pay_in_win w
JOIN users_clean u ON w.user_id = u.user_id;


-- [Q3.1] Split check (SRM), observation window completeness, and balance check (MAIN)
SELECT
    'overall_srm' AS check_name,
    COUNT(*) AS total_users,
    COUNT(*) FILTER (WHERE variant = 'A') AS users_a,
    COUNT(*) FILTER (WHERE variant = 'B') AS users_b,
    ROUND(100.0 * COUNT(*) FILTER (WHERE variant = 'B') / COUNT(*), 2) AS pct_b,
    ROUND(MIN(obs_days), 1) AS min_obs_days,
    COUNT(*) FILTER (WHERE obs_days < 30) AS under_30d_obs,
    COUNT(*) FILTER (WHERE hit_v62_pay_30d = 1 AND variant = 'A') AS v62_pay_users_a,
    COUNT(*) FILTER (WHERE hit_v62_pay_30d = 1 AND variant = 'B') AS v62_pay_users_b
FROM paywall_outcomes_main;

-- [Q3.1b] Balance by RAM tier, channel, and assignment week (MAIN)
SELECT 'device_ram_tier' AS dimension, device_ram_tier AS value,
       COUNT(*) FILTER (WHERE variant = 'A') AS users_a,
       COUNT(*) FILTER (WHERE variant = 'B') AS users_b,
       ROUND(100.0 * COUNT(*) FILTER (WHERE variant = 'B') / COUNT(*), 1) AS pct_b
FROM paywall_outcomes_main GROUP BY 1, 2
UNION ALL
SELECT 'acquisition_channel', acquisition_channel,
       COUNT(*) FILTER (WHERE variant = 'A'),
       COUNT(*) FILTER (WHERE variant = 'B'),
       ROUND(100.0 * COUNT(*) FILTER (WHERE variant = 'B') / COUNT(*), 1)
FROM paywall_outcomes_main GROUP BY 1, 2
UNION ALL
SELECT 'assign_week', CAST(DATE_TRUNC('week', assigned_at)::DATE AS VARCHAR),
       COUNT(*) FILTER (WHERE variant = 'A'),
       COUNT(*) FILTER (WHERE variant = 'B'),
       ROUND(100.0 * COUNT(*) FILTER (WHERE variant = 'B') / COUNT(*), 1)
FROM paywall_outcomes_main GROUP BY 1, 2
ORDER BY 1, 2;


-- [Q3.2] Outcomes per assigned user (7d & 30d): conversion, net rev/user, plan mix, refund rate (MAIN)
SELECT
    variant,
    COUNT(*) AS assigned_users,
    -- 7-day
    SUM(paid_7d) AS paid_7d,
    ROUND(100.0 * AVG(paid_7d), 2) AS conv_7d_pct,
    ROUND(AVG(net_rev_7d), 2) AS net_rev_per_user_7d,
    ROUND(100.0 * COUNT(*) FILTER (WHERE plan_7d = '12_month') / NULLIF(SUM(paid_7d), 0), 1) AS pct_12m_7d,
    ROUND(100.0 * SUM(refunded_7d) / NULLIF(SUM(paid_7d), 0), 2) AS refund_pct_7d,
    -- 30-day
    SUM(paid_30d) AS paid_30d,
    ROUND(100.0 * AVG(paid_30d), 2) AS conv_30d_pct,
    ROUND(AVG(net_rev_30d), 2) AS net_rev_per_user_30d,
    ROUND(100.0 * COUNT(*) FILTER (WHERE plan_30d = '12_month') / NULLIF(SUM(paid_30d), 0), 1) AS pct_12m_30d,
    ROUND(100.0 * SUM(refunded_30d) / NULLIF(SUM(paid_30d), 0), 2) AS refund_pct_30d
FROM paywall_outcomes_main
GROUP BY variant
ORDER BY variant;


-- [Q3.2b] Pre-assignment check: any user paid BEFORE assignment?
SELECT
    COUNT(DISTINCT t.user_id) AS users_paid_before_assignment
FROM paywall_clean t
JOIN payments_clean p
  ON t.user_id = p.user_id
 AND p.in_users_table
 AND p.status IN ('success', 'refunded')
 AND p.created_at_ist < t.assigned_at;


-- [Q3.3] B minus A with 95% confidence intervals (Welch CI) — MAIN vs SENSITIVITY
WITH stats AS (
    SELECT
        'MAIN (exclude 70 cross-overs)' AS dataset,
        '7d_conversion_pp' AS metric,
        COUNT(*) FILTER (WHERE variant = 'A') AS na,
        COUNT(*) FILTER (WHERE variant = 'B') AS nb,
        100.0 * AVG(paid_7d) FILTER (WHERE variant = 'A') AS mean_a,
        100.0 * AVG(paid_7d) FILTER (WHERE variant = 'B') AS mean_b,
        10000.0 * VAR_SAMP(paid_7d) FILTER (WHERE variant = 'A') AS var_a,
        10000.0 * VAR_SAMP(paid_7d) FILTER (WHERE variant = 'B') AS var_b
    FROM paywall_outcomes_main
    UNION ALL
    SELECT 'MAIN (exclude 70 cross-overs)', '30d_conversion_pp',
           COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
           100.0 * AVG(paid_30d) FILTER (WHERE variant = 'A'), 100.0 * AVG(paid_30d) FILTER (WHERE variant = 'B'),
           10000.0 * VAR_SAMP(paid_30d) FILTER (WHERE variant = 'A'), 10000.0 * VAR_SAMP(paid_30d) FILTER (WHERE variant = 'B')
    FROM paywall_outcomes_main
    UNION ALL
    SELECT 'MAIN (exclude 70 cross-overs)', '7d_net_rev_per_user_inr',
           COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
           AVG(net_rev_7d) FILTER (WHERE variant = 'A'), AVG(net_rev_7d) FILTER (WHERE variant = 'B'),
           VAR_SAMP(net_rev_7d) FILTER (WHERE variant = 'A'), VAR_SAMP(net_rev_7d) FILTER (WHERE variant = 'B')
    FROM paywall_outcomes_main
    UNION ALL
    SELECT 'MAIN (exclude 70 cross-overs)', '30d_net_rev_per_user_inr',
           COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
           AVG(net_rev_30d) FILTER (WHERE variant = 'A'), AVG(net_rev_30d) FILTER (WHERE variant = 'B'),
           VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'A'), VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'B')
    FROM paywall_outcomes_main
    UNION ALL
    SELECT 'SENSITIVITY (first assignment)', '7d_conversion_pp',
           COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
           100.0 * AVG(paid_7d) FILTER (WHERE variant = 'A'), 100.0 * AVG(paid_7d) FILTER (WHERE variant = 'B'),
           10000.0 * VAR_SAMP(paid_7d) FILTER (WHERE variant = 'A'), 10000.0 * VAR_SAMP(paid_7d) FILTER (WHERE variant = 'B')
    FROM paywall_outcomes_sens
    UNION ALL
    SELECT 'SENSITIVITY (first assignment)', '30d_conversion_pp',
           COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
           100.0 * AVG(paid_30d) FILTER (WHERE variant = 'A'), 100.0 * AVG(paid_30d) FILTER (WHERE variant = 'B'),
           10000.0 * VAR_SAMP(paid_30d) FILTER (WHERE variant = 'A'), 10000.0 * VAR_SAMP(paid_30d) FILTER (WHERE variant = 'B')
    FROM paywall_outcomes_sens
    UNION ALL
    SELECT 'SENSITIVITY (first assignment)', '7d_net_rev_per_user_inr',
           COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
           AVG(net_rev_7d) FILTER (WHERE variant = 'A'), AVG(net_rev_7d) FILTER (WHERE variant = 'B'),
           VAR_SAMP(net_rev_7d) FILTER (WHERE variant = 'A'), VAR_SAMP(net_rev_7d) FILTER (WHERE variant = 'B')
    FROM paywall_outcomes_sens
    UNION ALL
    SELECT 'SENSITIVITY (first assignment)', '30d_net_rev_per_user_inr',
           COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
           AVG(net_rev_30d) FILTER (WHERE variant = 'A'), AVG(net_rev_30d) FILTER (WHERE variant = 'B'),
           VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'A'), VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'B')
    FROM paywall_outcomes_sens
)
SELECT
    dataset,
    metric,
    ROUND(mean_a, 2) AS arm_a,
    ROUND(mean_b, 2) AS arm_b,
    ROUND(mean_b - mean_a, 2) AS b_minus_a,
    ROUND((mean_b - mean_a) - 1.96 * SQRT(var_a / na + var_b / nb), 2) AS ci95_low,
    ROUND((mean_b - mean_a) + 1.96 * SQRT(var_a / na + var_b / nb), 2) AS ci95_high,
    ROUND((mean_b - mean_a) / SQRT(var_a / na + var_b / nb), 2) AS z_score
FROM stats;


-- [Q3.4] EXPLORATORY subgroup breakdown: 30-day conversion & net rev/user by RAM tier and channel (MAIN)
-- Labelled EXPLORATORY: not powered for subgroup decisions; watch for multiple-testing noise.
WITH sub AS (
    SELECT 'device_ram_tier' AS dimension, device_ram_tier AS value, variant, paid_30d, net_rev_30d, plan_30d
    FROM paywall_outcomes_main
    UNION ALL
    SELECT 'acquisition_channel', acquisition_channel, variant, paid_30d, net_rev_30d, plan_30d
    FROM paywall_outcomes_main
),
agg AS (
    SELECT
        dimension, value,
        COUNT(*) FILTER (WHERE variant = 'A') AS na,
        COUNT(*) FILTER (WHERE variant = 'B') AS nb,
        AVG(paid_30d) FILTER (WHERE variant = 'A') AS pa,
        AVG(paid_30d) FILTER (WHERE variant = 'B') AS pb,
        AVG(net_rev_30d) FILTER (WHERE variant = 'A') AS ra,
        AVG(net_rev_30d) FILTER (WHERE variant = 'B') AS rb,
        VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'A') AS vra,
        VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'B') AS vrb
    FROM sub
    GROUP BY dimension, value
)
SELECT
    dimension, value, na, nb,
    ROUND(100.0 * pa, 2) AS conv30_a_pct,
    ROUND(100.0 * pb, 2) AS conv30_b_pct,
    ROUND(100.0 * (pb - pa), 2) AS conv_diff_pp,
    ROUND(ra, 2) AS rev30_a,
    ROUND(rb, 2) AS rev30_b,
    ROUND(rb - ra, 2) AS rev_diff_inr,
    ROUND((rb - ra) - 1.96 * SQRT(vra / na + vrb / nb), 2) AS rev_ci_low,
    ROUND((rb - ra) + 1.96 * SQRT(vra / na + vrb / nb), 2) AS rev_ci_high
FROM agg
ORDER BY dimension, value;


-- [Q3.5] Inputs for 12-month renewal break-even calculation (MAIN, 30-day cohort)
-- Separates 1-month and 12-month pass counts and refund rates by arm.
SELECT
    variant,
    plan_30d,
    COUNT(*) AS paid_users_30d,
    COUNT(*) FILTER (WHERE refunded_30d = 1) AS refunded_users,
    ROUND(100.0 * COUNT(*) FILTER (WHERE refunded_30d = 1) / COUNT(*), 2) AS refund_pct,
    ROUND(SUM(net_rev_30d), 0) AS total_net_rev_30d,
    ROUND(SUM(net_rev_30d) / (SELECT COUNT(*) FROM paywall_outcomes_main m2 WHERE m2.variant = m.variant), 2) AS rev_contrib_per_assigned_user
FROM paywall_outcomes_main m
WHERE paid_30d = 1
GROUP BY variant, plan_30d
ORDER BY variant, plan_30d;

-- [Q3.5b] Refund rate by plan (overall across both arms in test — to check whether 1m vs 12m refunds differ)
SELECT
    plan_30d,
    COUNT(*) AS paid_users_30d,
    SUM(refunded_30d) AS refunded_users,
    ROUND(100.0 * SUM(refunded_30d) / COUNT(*), 2) AS refund_pct
FROM paywall_outcomes_main
WHERE paid_30d = 1
GROUP BY plan_30d
ORDER BY plan_30d;



-- =============================================================================
-- PHASE 5 EXPORTS: Summary CSVs written directly from SQL into outputs/
-- =============================================================================

-- [Export 1] outputs/dash_kpis.csv — KPI strip (ALL 4 cards aligned to latest complete 7d signup cohort: Nov 23-29)
-- Compares Nov 23-29 vs previous week (Nov 16-22) and Sep 14-Oct 11 baseline weekly average (4 full weeks).
-- Cohort only (in_users_table = TRUE), so pre-export payers never distort comparisons.
COPY (
    WITH weekly_cohort AS (
        SELECT
            u.signup_week AS wk,
            COUNT(*) AS signups,
            SUM(u.paid_7d) AS paid_7d,
            ROUND(100.0 * AVG(u.paid_7d), 2) AS conv_7d_pct,
            COALESCE(SUM(nr.net_rev_7d), 0) AS net_rev_7d
        FROM user_conversion_base u
        LEFT JOIN (
            SELECT
                u2.user_id,
                SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u2.signup_at + INTERVAL '7 days') AS net_rev_7d
            FROM users_clean u2
            JOIN payments_clean p ON u2.user_id = p.user_id AND p.in_users_table
            GROUP BY u2.user_id
        ) nr ON u.user_id = nr.user_id
        WHERE u.obs_days >= 7
          AND u.signup_week BETWEEN DATE '2026-09-14' AND DATE '2026-11-23'
        GROUP BY u.signup_week
    ),
    base_avg AS (
        SELECT
            ROUND(AVG(signups), 0) AS signups_b,
            ROUND(100.0 * SUM(paid_7d) / SUM(signups), 2) AS conv_b,
            ROUND(AVG(paid_7d), 0) AS paid_b,
            ROUND(AVG(net_rev_7d), 0) AS rev_b
        FROM weekly_cohort
        WHERE wk BETWEEN DATE '2026-09-14' AND DATE '2026-10-05'
    ),
    kpis AS (
        SELECT
            'Signups' AS kpi,
            'Nov 23-29 (7d cohort)' AS latest_period,
            (SELECT signups FROM weekly_cohort WHERE wk = DATE '2026-11-23') AS latest_val,
            (SELECT signups FROM weekly_cohort WHERE wk = DATE '2026-11-16') AS prev_wk_val,
            (SELECT signups_b FROM base_avg) AS baseline_val,
            'count' AS unit
        UNION ALL
        SELECT
            '7-day Conversion (%)',
            'Nov 23-29 (7d cohort)',
            (SELECT conv_7d_pct FROM weekly_cohort WHERE wk = DATE '2026-11-23'),
            (SELECT conv_7d_pct FROM weekly_cohort WHERE wk = DATE '2026-11-16'),
            (SELECT conv_b FROM base_avg),
            'pct'
        UNION ALL
        SELECT
            '7-day Paid Users',
            'Nov 23-29 (7d cohort)',
            (SELECT paid_7d FROM weekly_cohort WHERE wk = DATE '2026-11-23'),
            (SELECT paid_7d FROM weekly_cohort WHERE wk = DATE '2026-11-16'),
            (SELECT paid_b FROM base_avg),
            'count'
        UNION ALL
        SELECT
            '7-day Net Revenue (₹)',
            'Nov 23-29 (7d cohort)',
            (SELECT net_rev_7d FROM weekly_cohort WHERE wk = DATE '2026-11-23'),
            (SELECT net_rev_7d FROM weekly_cohort WHERE wk = DATE '2026-11-16'),
            (SELECT rev_b FROM base_avg),
            'inr'
    )
    SELECT
        kpi,
        latest_period,
        latest_val,
        prev_wk_val,
        ROUND(latest_val - prev_wk_val, 2) AS vs_prev_wk,
        baseline_val,
        ROUND(latest_val - baseline_val, 2) AS vs_baseline,
        unit
    FROM kpis
) TO 'outputs/dash_kpis.csv' (HEADER, DELIMITER ',');

-- [Export 2] outputs/dash_weekly_conv.csv — Weekly 7-day conversion (complete full weeks only for chart)
COPY (
    SELECT
        signup_week,
        STRFTIME(signup_week, '%d %b') AS week_label,
        COUNT(*) AS signups,
        SUM(paid_7d) AS paid_7d,
        ROUND(100.0 * AVG(paid_7d), 2) AS conv_7d_pct,
        ROUND(100.0 * AVG(paid_7d) FILTER (WHERE acquisition_channel <> 'influencer'), 2) AS non_inf_conv_7d_pct,
        ROUND(100.0 * AVG(paid_7d) FILTER (WHERE acquisition_channel = 'influencer'), 2) AS inf_conv_7d_pct,
        SUM(paid_7d) FILTER (WHERE acquisition_channel = 'influencer') AS inf_paid_7d,
        SUM(paid_7d) FILTER (WHERE acquisition_channel <> 'influencer') AS non_inf_paid_7d
    FROM user_conversion_base
    WHERE signup_week BETWEEN DATE '2026-09-14' AND DATE '2026-11-23'
    GROUP BY signup_week
    ORDER BY signup_week
) TO 'outputs/dash_weekly_conv.csv' (HEADER, DELIMITER ',');

-- [Export 3] outputs/dash_payment_success.csv — Payment success by app_version and RAM tier (Nov 9 - Dec 9 IST)
COPY (
    WITH agg AS (
        SELECT
            u.device_ram_tier AS ram_tier,
            ROUND(100.0 * COUNT(*) FILTER (WHERE p.app_version = '6.1' AND p.status IN ('success', 'refunded'))
                  / NULLIF(COUNT(*) FILTER (WHERE p.app_version = '6.1'), 0), 1) AS v61_success_pct,
            ROUND(100.0 * COUNT(*) FILTER (WHERE p.app_version = '6.2' AND p.status IN ('success', 'refunded'))
                  / NULLIF(COUNT(*) FILTER (WHERE p.app_version = '6.2'), 0), 1) AS v62_success_pct,
            COUNT(*) FILTER (WHERE p.app_version = '6.1') AS v61_attempts,
            COUNT(*) FILTER (WHERE p.app_version = '6.2') AS v62_attempts
        FROM payments_clean p
        JOIN users_clean u ON p.user_id = u.user_id
        WHERE p.in_users_table
          AND p.created_at_ist >= TIMESTAMP '2026-11-09 00:00:00'
        GROUP BY u.device_ram_tier
    )
    SELECT
        ram_tier,
        ram_tier || chr(10) || '(n=' || v61_attempts || ' / ' || v62_attempts || ')' AS ram_label,
        v61_success_pct,
        v62_success_pct,
        v61_attempts,
        v62_attempts
    FROM agg
    ORDER BY CASE ram_tier WHEN 'low' THEN 1 WHEN 'mid' THEN 2 ELSE 3 END
) TO 'outputs/dash_payment_success.csv' (HEADER, DELIMITER ',');

-- [Export 4] outputs/dash_weekly_funnel.csv — Weekly 7-day funnel (% of signups, complete full weeks only)
COPY (
    SELECT
        signup_week,
        STRFTIME(signup_week, '%d %b') AS week_label,
        COUNT(*) AS signups,
        ROUND(100.0 * AVG(vl_7d), 1) AS view_listing_pct,
        ROUND(100.0 * AVG(cs_7d), 1) AS contact_seller_pct,
        ROUND(100.0 * AVG(pv_7d), 1) AS paywall_view_pct,
        ROUND(100.0 * AVG(ps_7d), 1) AS payment_start_pct,
        ROUND(100.0 * AVG(paid_7d), 1) AS paid_7d_pct
    FROM user_conversion_base
    WHERE signup_week BETWEEN DATE '2026-09-14' AND DATE '2026-11-23'
    GROUP BY signup_week
    ORDER BY signup_week
) TO 'outputs/dash_weekly_funnel.csv' (HEADER, DELIMITER ',');

-- [Export 5] outputs/dash_channel_7d.csv — Channel spend & 7-day cost per paid user (Sep 10 - Dec 2 IST)
COPY (
    WITH ch_u AS (
        SELECT
            acquisition_channel AS channel,
            COUNT(*) AS signups_7d,
            SUM(paid_7d) AS paid_7d,
            ROUND(100.0 * AVG(paid_7d), 2) AS conv_7d_pct
        FROM user_conversion_base
        WHERE signup_at >= TIMESTAMP '2026-09-10' AND signup_at < TIMESTAMP '2026-12-03'
        GROUP BY acquisition_channel
    ),
    ch_s AS (
        SELECT
            channel,
            ROUND(SUM(spend_inr), 0) AS spend_7d
        FROM marketing_clean
        WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-12-02'
        GROUP BY channel
    ),
    ch_r AS (
        SELECT
            u.acquisition_channel AS channel,
            COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'), 0) AS net_rev_7d
        FROM users_clean u
        LEFT JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table
        WHERE u.signup_at >= TIMESTAMP '2026-09-10' AND u.signup_at < TIMESTAMP '2026-12-03'
        GROUP BY u.acquisition_channel
    )
    SELECT
        u.channel,
        CAST(COALESCE(s.spend_7d, 0) AS BIGINT) AS spend_inr,
        u.signups_7d,
        u.paid_7d,
        u.conv_7d_pct,
        ROUND(s.spend_7d / NULLIF(u.paid_7d, 0), 2) AS cost_per_paid_7d,
        ROUND(r.net_rev_7d / NULLIF(s.spend_7d, 0), 2) AS net_rev_per_rupee_7d
    FROM ch_u u
    LEFT JOIN ch_s s ON u.channel = s.channel
    LEFT JOIN ch_r r ON u.channel = r.channel
    ORDER BY cost_per_paid_7d ASC NULLS LAST
) TO 'outputs/dash_channel_7d.csv' (HEADER, DELIMITER ',');

-- [Export 6] outputs/q1_decomp.csv — Q1 Shapley decomposition for slides
COPY (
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
    )
    SELECT
        ROUND(100.0 * SUM(wb * rb), 2) AS base_pct,
        ROUND(100.0 * SUM(wr * rr), 2) AS rec_pct,
        ROUND(100.0 * (SUM(wr * rr) - SUM(wb * rb)), 2) AS total_diff_pp,
        ROUND(100.0 * (SUM((wr - wb) * rb) + SUM((wr - wb) * rr)) / 2.0, 2) AS shapley_mix_pp,
        ROUND(100.0 * (SUM(wr * (rr - rb)) FILTER (WHERE ram = 'low') + SUM(wb * (rr - rb)) FILTER (WHERE ram = 'low')) / 2.0, 2) AS shapley_low_ram_pp,
        ROUND(100.0 * (SUM(wr * (rr - rb)) FILTER (WHERE ram IN ('mid', 'high')) + SUM(wb * (rr - rb)) FILTER (WHERE ram IN ('mid', 'high'))) / 2.0, 2) AS shapley_residual_pp
    FROM sh
) TO 'outputs/q1_decomp.csv' (HEADER, DELIMITER ',');

-- [Export 7] outputs/q2_campaigns.csv — Q2 30-day campaign summary for slides
COPY (
    WITH user_pay AS (
        SELECT
            u.user_id, CAST(u.signup_at AS DATE) AS dt, u.acquisition_channel AS channel,
            COALESCE(u.campaign_id, 'organic') AS campaign_id,
            MAX(CASE WHEN p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '30 days' THEN 1 ELSE 0 END) AS paid_30d,
            COALESCE(SUM(p.amount_inr) FILTER (WHERE p.status = 'success' AND p.created_at_ist <= u.signup_at + INTERVAL '30 days'), 0) AS net_rev_30d
        FROM users_clean u
        LEFT JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table
        WHERE u.signup_at < TIMESTAMP '2026-11-10'
        GROUP BY 1, 2, 3, 4
    ),
    ua AS (SELECT channel, campaign_id, COUNT(*) AS signups_30d, SUM(paid_30d) AS paid_30d, SUM(net_rev_30d) AS net_rev_30d FROM user_pay GROUP BY 1, 2),
    sp AS (SELECT campaign_id, SUM(spend_inr) AS spend_30d FROM marketing_clean WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-11-09' GROUP BY 1)
    SELECT u.channel, u.campaign_id, CAST(ROUND(COALESCE(s.spend_30d, 0), 0) AS BIGINT) AS spend_30d, u.signups_30d, u.paid_30d,
           ROUND(s.spend_30d / NULLIF(u.paid_30d, 0), 2) AS cac_30d,
           ROUND(u.net_rev_30d / NULLIF(s.spend_30d, 0), 2) AS net_rev_per_rupee_30d
    FROM ua u LEFT JOIN sp s ON u.campaign_id = s.campaign_id
    ORDER BY net_rev_per_rupee_30d DESC NULLS LAST
) TO 'outputs/q2_campaigns.csv' (HEADER, DELIMITER ',');

-- [Export 8] outputs/q3_paywall_main.csv — Q3 paywall test summary for slides
COPY (
    SELECT
        variant,
        COUNT(*) AS assigned_users,
        SUM(paid_30d) AS paid_30d,
        ROUND(100.0 * AVG(paid_30d), 2) AS conv_30d_pct,
        ROUND(AVG(net_rev_30d), 2) AS net_rev_per_user_30d,
        ROUND(100.0 * COUNT(*) FILTER (WHERE plan_30d = '12_month') / NULLIF(SUM(paid_30d), 0), 1) AS pct_12m_30d,
        ROUND(100.0 * SUM(refunded_30d) / NULLIF(SUM(paid_30d), 0), 2) AS refund_pct_30d
    FROM paywall_outcomes_main
    GROUP BY variant
    ORDER BY variant
) TO 'outputs/q3_paywall_main.csv' (HEADER, DELIMITER ',');

-- [Export 9] outputs/dash_incomplete_weeks.csv — Note of incomplete/partial weeks excluded from complete-week charts
COPY (
    SELECT
        signup_week,
        STRFTIME(signup_week, '%d %b') AS week_label,
        COUNT(*) AS signups,
        COUNT(*) FILTER (WHERE obs_days >= 7) AS signups_with_full_7d,
        ROUND(100.0 * AVG(paid_7d) FILTER (WHERE obs_days >= 7), 2) AS partial_conv_7d_pct,
        CASE
            WHEN signup_week = DATE '2026-09-07' THEN 'Partial start (Thu 10 Sep - Sun 13 Sep)'
            WHEN signup_week = DATE '2026-11-30' THEN 'Incomplete 7d (only 3,123 of 7,560 aged >= 7d)'
            WHEN signup_week = DATE '2026-12-07' THEN 'Incomplete week & < 7d old (Mon 7 Dec - Wed 9 Dec)'
        END AS note
    FROM user_conversion_base
    WHERE signup_week IN (DATE '2026-09-07', DATE '2026-11-30', DATE '2026-12-07')
    GROUP BY signup_week
    ORDER BY signup_week
) TO 'outputs/dash_incomplete_weeks.csv' (HEADER, DELIMITER ',');

-- [Export 10] outputs/q1_hop_compare.csv — HoP PDF chart vs clean paid_ever vs 7d (complete) for Slide 2
COPY (
    WITH raw_s AS (
        SELECT DISTINCT user_id FROM raw_payments WHERE status = 'success'
    ),
    raw_wk AS (
        SELECT DATE_TRUNC('week', u.signup_at)::DATE AS signup_week,
               ROUND(100.0 * COUNT(r.user_id) / COUNT(*), 1) AS hop_pdf_pct
        FROM raw_users u LEFT JOIN raw_s r ON u.user_id = r.user_id
        GROUP BY 1
    ),
    clean_wk AS (
        SELECT
            signup_week,
            STRFTIME(signup_week, '%d %b') AS week_label,
            COUNT(*) AS signups,
            ROUND(100.0 * AVG(paid_ever), 2) AS clean_paid_ever_pct,
            CASE WHEN COUNT(*) FILTER (WHERE obs_days >= 7) = COUNT(*) AND signup_week >= DATE '2026-09-14'
                 THEN ROUND(100.0 * AVG(paid_7d), 2) ELSE NULL END AS clean_7d_pct
        FROM user_conversion_base
        GROUP BY 1
    )
    SELECT c.signup_week, c.week_label, c.signups, r.hop_pdf_pct, c.clean_paid_ever_pct, c.clean_7d_pct
    FROM clean_wk c JOIN raw_wk r ON c.signup_week = r.signup_week
    ORDER BY c.signup_week
) TO 'outputs/q1_hop_compare.csv' (HEADER, DELIMITER ',');

-- [Export 11] outputs/q1_inf_volume.csv — Influencer vs non-influencer weekly volume for Slide 3
COPY (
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
    FROM base GROUP BY 1, 2 ORDER BY 1, 2
) TO 'outputs/q1_inf_volume.csv' (HEADER, DELIMITER ',');

-- [Export 12] outputs/q1_recovery.csv — Q1.8 recovery summary for Slide 3
COPY (
    WITH cohort_7d_attempts AS (
        SELECT u.user_id, DATE_TRUNC('week', u.signup_at)::DATE AS signup_wk,
               MIN(p.app_version) AS app_version,
               MAX(CASE WHEN p.status IN ('success', 'refunded') THEN 1 ELSE 0 END) AS paid_7d
        FROM users_clean u
        JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table AND p.created_at_ist <= u.signup_at + INTERVAL '7 days'
        WHERE u.device_ram_tier = 'low'
          AND u.signup_at >= TIMESTAMP '2026-11-09'
          AND u.signup_at + INTERVAL '7 days' <= TIMESTAMP '2026-12-10'
        GROUP BY 1, 2
    ),
    v61 AS (SELECT AVG(paid_7d) AS r61 FROM cohort_7d_attempts WHERE app_version = '6.1'),
    v62 AS (
        SELECT COUNT(*) / 2.0 AS u_wk, SUM(paid_7d) / 2.0 AS p_wk, AVG(paid_7d) AS r62
        FROM cohort_7d_attempts
        WHERE app_version = '6.2' AND signup_wk IN (DATE '2026-11-16', DATE '2026-11-23')
    ),
    rev AS (
        SELECT SUM(amount_inr) FILTER (WHERE status = 'success') * 1.0
               / COUNT(DISTINCT user_id) FILTER (WHERE status IN ('success', 'refunded')) AS nrpu
        FROM payments_clean WHERE in_users_table
    )
    SELECT ROUND(v62.u_wk, 1) AS attempt_users_per_wk,
           ROUND(100.0 * v62.r62, 2) AS v62_pct,
           ROUND(100.0 * v61.r61, 2) AS v61_pct,
           ROUND(v62.u_wk * (v61.r61 - v62.r62), 1) AS recovered_paid_per_wk,
           ROUND(v62.u_wk * (v61.r61 - v62.r62) * rev.nrpu, 0) AS recovered_net_rev_per_wk
    FROM v62, v61, rev
) TO 'outputs/q1_recovery.csv' (HEADER, DELIMITER ',');

-- [Export 13] outputs/q2_budget_split.csv — Revised ₹3 lakh split for Slide 4
COPY (
    WITH cac_ref AS (
        SELECT u.campaign_id, m.spend_30d / u.paid_30d AS cac_30d
        FROM (
            SELECT u.campaign_id,
                   COUNT(DISTINCT u.user_id) FILTER (WHERE p.status IN ('success', 'refunded') AND p.created_at_ist <= u.signup_at + INTERVAL '30 days') AS paid_30d
            FROM users_clean u LEFT JOIN payments_clean p ON u.user_id = p.user_id AND p.in_users_table
            WHERE u.signup_at < TIMESTAMP '2026-11-10' AND u.campaign_id IS NOT NULL
            GROUP BY 1
        ) u
        JOIN (
            SELECT campaign_id, SUM(spend_inr) AS spend_30d
            FROM marketing_clean WHERE date BETWEEN DATE '2026-09-10' AND DATE '2026-11-09' GROUP BY 1
        ) m ON u.campaign_id = m.campaign_id
    ),
    plan AS (
        SELECT * FROM (VALUES
            ('M_BUYER',     110000.0),
            ('G_UAC_2',      90000.0),
            ('G_UAC_1',      50000.0),
            ('M_SELLER',     25000.0),
            ('TEST_BUDGET',  15000.0),
            ('REF_IN_APP',   10000.0)
        ) t(campaign_id, extra_budget_inr)
    )
    SELECT
        p.campaign_id,
        CAST(p.extra_budget_inr AS BIGINT) AS extra_budget_inr,
        ROUND(100.0 * p.extra_budget_inr / 300000.0, 1) AS share_pct,
        ROUND(c.cac_30d, 2) AS pre_bug_cac_30d,
        CASE WHEN p.campaign_id = 'TEST_BUDGET' THEN 0 ELSE ROUND(p.extra_budget_inr / (c.cac_30d * 1.50), 0) END AS paid_cautious,
        CASE WHEN p.campaign_id = 'TEST_BUDGET'
             THEN ROUND(p.extra_budget_inr / ((SELECT cac_30d FROM cac_ref WHERE campaign_id = 'INF_REELS') * 1.20), 0)
             ELSE ROUND(p.extra_budget_inr / (c.cac_30d * 1.20), 0) END AS paid_optimistic
    FROM plan p LEFT JOIN cac_ref c ON p.campaign_id = c.campaign_id
    ORDER BY p.extra_budget_inr DESC
) TO 'outputs/q2_budget_split.csv' (HEADER, DELIMITER ',');

-- [Export 14] outputs/q3_ci_main.csv — Q3 MAIN B minus A with 95% CIs for Slide 5
COPY (
    WITH stats AS (
        SELECT '30d_conv_pp' AS metric,
               COUNT(*) FILTER (WHERE variant = 'A') AS na, COUNT(*) FILTER (WHERE variant = 'B') AS nb,
               100.0 * AVG(paid_30d) FILTER (WHERE variant = 'A') AS ma, 100.0 * AVG(paid_30d) FILTER (WHERE variant = 'B') AS mb,
               10000.0 * VAR_SAMP(paid_30d) FILTER (WHERE variant = 'A') AS va, 10000.0 * VAR_SAMP(paid_30d) FILTER (WHERE variant = 'B') AS vb
        FROM paywall_outcomes_main
        UNION ALL
        SELECT '30d_net_rev_inr',
               COUNT(*) FILTER (WHERE variant = 'A'), COUNT(*) FILTER (WHERE variant = 'B'),
               AVG(net_rev_30d) FILTER (WHERE variant = 'A'), AVG(net_rev_30d) FILTER (WHERE variant = 'B'),
               VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'A'), VAR_SAMP(net_rev_30d) FILTER (WHERE variant = 'B')
        FROM paywall_outcomes_main
    )
    SELECT metric, na, nb,
           ROUND(ma, 2) AS arm_a, ROUND(mb, 2) AS arm_b, ROUND(mb - ma, 2) AS diff,
           ROUND((mb - ma) - 1.96 * SQRT(va / na + vb / nb), 2) AS ci_low,
           ROUND((mb - ma) + 1.96 * SQRT(va / na + vb / nb), 2) AS ci_high
    FROM stats
) TO 'outputs/q3_ci_main.csv' (HEADER, DELIMITER ',');
