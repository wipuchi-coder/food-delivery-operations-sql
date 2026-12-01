\set ON_ERROR_STOP on
-- Run with psql on the local demo database after Steps 1–4.
-- VACUUM updates visibility for index-only scans in both benchmark phases.
-- Measured on PostgreSQL 16.16, 120,000 orders, synthetic seed 42.
-- Survey: median of three timed executions after one warm-up per query.
-- Q8 551.366 ms; Q1 426.766; Q7 374.636; Q2 356.882; Q3 299.585;
-- Q6 285.711; Q4 224.213; Q5 196.892. Selected Q8, Q1, and Q7.
--
-- A/B/C below used one warm-up and three measurements per query and phase.
-- The tables report the median execution and its root plan buffers (8 KiB).
-- hit/read are shared cache events, and temp read/write are spill events.
-- All measured shared reads were zero. No cold-cache I/O improvement is claimed.
-- A and B use the original query bodies. C also applies equivalent rewrites.
--
-- Q1 | stage   ms       shared hit/read  temp read/write | delivery_orders scan
--      A       415.749       5030/0          492/494    | sequential (three)
--      B       460.834       5030/0          492/494    | sequential (three)
--      C        94.224       2936/0            2/2      | sequential (two)
-- A/B: dim_date expansion reads the order table twice for bounds. The date-key
-- merge join performs an external merge sort over 105,583 completed orders.
-- C: derive UTC year directly, scan once for bounds, and join only the restaurant
-- needed to assign a city. The broad Delivered filter still favors a seq scan.
-- A to B: +45.085 ms and identical buffer counts. A to C: -321.525 ms (-77.3%).
--
-- Q7 | stage   ms       shared hit/read  temp read/write | delivery_orders scan
--      A       355.024       1718/0          440/441    | sequential
--      B       349.512       1718/0          440/441    | sequential
--      C        94.134        987/0            0/0      | index-only
-- A/B: the expanded view joins do not preserve (user_id, order_ts, order_id)
-- order. Sorting 105,583 rows before LAG spills to disk.
-- C: enforced foreign keys make the dimension joins redundant for this query.
-- The user/time covering index supplies window order with zero heap fetches.
-- A to B: -5.512 ms with an unchanged plan. A to C: -260.890 ms (-73.5%).
--
-- Q8 | stage   ms       shared hit/read  temp read/write | delivery_orders scan
--      A       468.576       3354/0         2030/2033   | sequential (two)
--      B       485.740       3354/0         2030/2033   | sequential (two)
--      C       117.979       2450/0            0/0      | sequential + index-only
-- A/B: one branch finds the observation cutoff. The other sorts 114,081 rows
-- for LEAD and spills again when grouping the eligible delivery cohorts.
-- C: the cutoff still uses a seq scan. The chronological window uses an
-- index-only scan with zero heap fetches and no temp I/O at this scale.
-- A to B: +17.164 ms and identical buffer counts. A to C: -350.597 ms (-74.8%).
--
-- A vs. B showed no scan changes from indexing alone. The partial delivered
-- index is a candidate for revenue/rating lookups; it was not chosen in these
-- plans. The two indexes add storage and write overhead. Reassess with the
-- production workload before keeping them there.
-- EXCEPT ALL in both directions returned zero differing rows for Q1, Q7, Q8.

VACUUM (ANALYZE) public.delivery_orders;

BEGIN;
-- Reset only the two indexes owned by this benchmark so it can be rerun.
DROP INDEX IF EXISTS public.delivery_orders_perf_user_time_idx;
DROP INDEX IF EXISTS public.delivery_orders_perf_delivered_restaurant_idx;


CREATE TEMP VIEW original_q1 AS
WITH years AS (
    SELECT DISTINCT year FROM public.dim_date
),
annual AS (
    SELECT
        f.city_id,
        d.year,
        SUM(f.order_amount) AS revenue,
        COUNT(*) AS completed_orders
    FROM public.fact_delivery_orders AS f
    JOIN public.dim_date AS d USING (date_key)
    WHERE f.is_completed
    GROUP BY f.city_id, d.year
),
annual_by_city AS (
    SELECT
        c.city_id,
        c.city_name,
        y.year,
        COALESCE(a.revenue, 0.00) AS revenue,
        COALESCE(a.completed_orders, 0) AS completed_orders
    FROM public.dim_city AS c
    CROSS JOIN years AS y
    LEFT JOIN annual AS a ON a.city_id = c.city_id AND a.year = y.year
),
comparison AS (
    SELECT *,
        LAG(revenue) OVER city_year AS prior_revenue,
        LAG(completed_orders) OVER city_year AS prior_orders
    FROM annual_by_city
    WINDOW city_year AS (PARTITION BY city_name, city_id ORDER BY year)
)
SELECT
    city_name,
    year,
    revenue,
    completed_orders,
    ROUND(100.0 * (revenue - prior_revenue) / NULLIF(prior_revenue, 0), 2) AS revenue_yoy_pct,
    ROUND(100.0 * (completed_orders - prior_orders) / NULLIF(prior_orders, 0), 2) AS orders_yoy_pct
FROM comparison
ORDER BY city_name, city_id, year;

CREATE TEMP VIEW original_q7 AS
WITH sequenced AS (
    SELECT
        f.user_id,
        EXTRACT(EPOCH FROM (f.order_ts - LAG(f.order_ts) OVER (
            PARTITION BY f.user_id ORDER BY f.order_ts, f.order_id
        ))) / 86400.0 AS days_since_last_order
    FROM public.fact_delivery_orders AS f
    JOIN public.dim_user AS u USING (user_id)
    WHERE f.is_completed
),
user_frequency AS (
    SELECT user_id, COUNT(*) AS completed_orders, AVG(days_since_last_order) AS avg_gap_days
    FROM sequenced
    GROUP BY user_id
    HAVING COUNT(*) >= 2
),
quartiles AS (
    SELECT *,
        NTILE(4) OVER (ORDER BY completed_orders DESC, avg_gap_days, user_id) AS frequency_quartile
    FROM user_frequency
)
SELECT
    frequency_quartile,
    COUNT(*) AS recurring_users,
    MIN(completed_orders) AS min_completed_orders,
    MAX(completed_orders) AS max_completed_orders,
    ROUND(AVG(completed_orders), 2) AS avg_completed_orders,
    ROUND(AVG(avg_gap_days), 2) AS avg_days_between_orders
FROM quartiles
GROUP BY frequency_quartile
ORDER BY frequency_quartile;

CREATE TEMP VIEW original_q8 AS
WITH observation AS (
    SELECT MAX(order_ts) AS observed_until FROM public.fact_delivery_orders
),
sequenced AS (
    SELECT
        order_ts,
        delivery_time_mins,
        is_late_delivery,
        rating_given,
        LEAD(order_ts) OVER (PARTITION BY user_id ORDER BY order_ts, order_id) AS next_order_ts
    FROM public.fact_delivery_orders
    WHERE order_status IN ('Delivered', 'Delayed')
),
cohorts AS (
    SELECT
        s.*,
        s.next_order_ts <= s.order_ts + INTERVAL '720 hours' AS repurchased_in_30d
    FROM sequenced AS s
    CROSS JOIN observation AS o
    WHERE s.delivery_time_mins IS NOT NULL
      AND s.order_ts + INTERVAL '720 hours' <= o.observed_until
)
SELECT
    CASE WHEN is_late_delivery THEN 'Tardía' ELSE 'A tiempo' END AS delivery_cohort,
    COUNT(*) AS eligible_deliveries,
    COUNT(rating_given) AS rated_deliveries,
    ROUND(AVG(rating_given), 2) AS avg_rating,
    COUNT(*) FILTER (WHERE repurchased_in_30d) AS repurchases_30d,
    ROUND(100.0 * COUNT(*) FILTER (WHERE repurchased_in_30d) / COUNT(*), 2) AS repurchase_30d_pct
FROM cohorts
GROUP BY is_late_delivery
ORDER BY is_late_delivery;

\echo baseline Q1
\o /dev/null
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q1;
\o
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q1;

\echo baseline Q7
\o /dev/null
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q7;
\o
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q7;

\echo baseline Q8
\o /dev/null
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q8;
\o
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q8;

-- The first two key columns support per-user chronological scans. order_id
-- keeps tied timestamps deterministic and the payload covers the Q8 window input.
CREATE INDEX delivery_orders_perf_user_time_idx
    ON public.delivery_orders (user_id, order_ts, order_id)
    INCLUDE (order_status, delivery_time_mins, rating_given);

-- The partial index covers completed-order revenue and rating queries by restaurant.
CREATE INDEX delivery_orders_perf_delivered_restaurant_idx
    ON public.delivery_orders (restaurant_id, order_ts)
    INCLUDE (order_amount, rating_given)
    WHERE order_status = 'Delivered';

ANALYZE public.delivery_orders;

\echo indexed Q1
\o /dev/null
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q1;
\o
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q1;

\echo indexed Q7
\o /dev/null
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q7;
\o
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q7;

\echo indexed Q8
\o /dev/null
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q8;
\o
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM original_q8;

CREATE TEMP VIEW tuned_q1 AS
WITH bounds AS (
    SELECT MIN(EXTRACT(YEAR FROM order_ts AT TIME ZONE 'UTC'))::integer AS first_year,
           MAX(EXTRACT(YEAR FROM order_ts AT TIME ZONE 'UTC'))::integer AS last_year
    FROM public.delivery_orders
),
years AS (
    SELECT generate_series(first_year, last_year) AS year FROM bounds
),
annual AS (
    SELECT r.city_id,
           EXTRACT(YEAR FROM o.order_ts AT TIME ZONE 'UTC')::integer AS year,
           SUM(o.order_amount) AS revenue,
           COUNT(*) AS completed_orders
    FROM public.delivery_orders AS o
    JOIN public.restaurants AS r USING (restaurant_id)
    WHERE o.order_status = 'Delivered'
    GROUP BY r.city_id, year
),
annual_by_city AS (
    SELECT c.city_id, c.city_name, y.year,
           COALESCE(a.revenue, 0.00) AS revenue,
           COALESCE(a.completed_orders, 0) AS completed_orders
    FROM public.dim_city AS c
    CROSS JOIN years AS y
    LEFT JOIN annual AS a ON a.city_id = c.city_id AND a.year = y.year
),
comparison AS (
    SELECT *,
           LAG(revenue) OVER city_year AS prior_revenue,
           LAG(completed_orders) OVER city_year AS prior_orders
    FROM annual_by_city
    WINDOW city_year AS (PARTITION BY city_name, city_id ORDER BY year)
)
SELECT city_name, year, revenue, completed_orders,
       ROUND(100.0 * (revenue - prior_revenue) / NULLIF(prior_revenue, 0), 2) AS revenue_yoy_pct,
       ROUND(100.0 * (completed_orders - prior_orders) / NULLIF(prior_orders, 0), 2) AS orders_yoy_pct
FROM comparison
ORDER BY city_name, city_id, year;

CREATE TEMP VIEW tuned_q7 AS
WITH sequenced AS (
    SELECT user_id,
           EXTRACT(EPOCH FROM (order_ts - LAG(order_ts) OVER (
               PARTITION BY user_id ORDER BY order_ts, order_id
           ))) / 86400.0 AS days_since_last_order
    FROM public.delivery_orders
    WHERE order_status = 'Delivered'
),
user_frequency AS (
    SELECT user_id, COUNT(*) AS completed_orders, AVG(days_since_last_order) AS avg_gap_days
    FROM sequenced
    GROUP BY user_id
    HAVING COUNT(*) >= 2
),
quartiles AS (
    SELECT *, NTILE(4) OVER (ORDER BY completed_orders DESC, avg_gap_days, user_id) AS frequency_quartile
    FROM user_frequency
)
SELECT frequency_quartile,
       COUNT(*) AS recurring_users,
       MIN(completed_orders) AS min_completed_orders,
       MAX(completed_orders) AS max_completed_orders,
       ROUND(AVG(completed_orders), 2) AS avg_completed_orders,
       ROUND(AVG(avg_gap_days), 2) AS avg_days_between_orders
FROM quartiles
GROUP BY frequency_quartile
ORDER BY frequency_quartile;

CREATE TEMP VIEW tuned_q8 AS
WITH observation AS (
    SELECT MAX(order_ts) AS observed_until FROM public.delivery_orders
),
sequenced AS (
    SELECT order_ts, delivery_time_mins, delivery_time_mins > 45 AS is_late_delivery,
           rating_given,
           LEAD(order_ts) OVER (PARTITION BY user_id ORDER BY order_ts, order_id) AS next_order_ts
    FROM public.delivery_orders
    WHERE order_status IN ('Delivered', 'Delayed')
),
cohorts AS (
    SELECT s.*, s.next_order_ts <= s.order_ts + INTERVAL '720 hours' AS repurchased_in_30d
    FROM sequenced AS s
    CROSS JOIN observation AS o
    WHERE s.delivery_time_mins IS NOT NULL
      AND s.order_ts + INTERVAL '720 hours' <= o.observed_until
)
SELECT CASE WHEN is_late_delivery THEN 'Tardía' ELSE 'A tiempo' END AS delivery_cohort,
       COUNT(*) AS eligible_deliveries,
       COUNT(rating_given) AS rated_deliveries,
       ROUND(AVG(rating_given), 2) AS avg_rating,
       COUNT(*) FILTER (WHERE repurchased_in_30d) AS repurchases_30d,
       ROUND(100.0 * COUNT(*) FILTER (WHERE repurchased_in_30d) / COUNT(*), 2) AS repurchase_30d_pct
FROM cohorts
GROUP BY is_late_delivery
ORDER BY is_late_delivery;

\echo tuned Q1
\o /dev/null
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM tuned_q1;
\o
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM tuned_q1;

\echo tuned Q7
\o /dev/null
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM tuned_q7;
\o
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM tuned_q7;

\echo tuned Q8
\o /dev/null
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM tuned_q8;
\o
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM tuned_q8;

SELECT 'Q1' AS query, COUNT(*) AS differing_rows
FROM (
    (SELECT * FROM original_q1 EXCEPT ALL SELECT * FROM tuned_q1)
    UNION ALL
    (SELECT * FROM tuned_q1 EXCEPT ALL SELECT * FROM original_q1)
) AS differences;

SELECT 'Q7' AS query, COUNT(*) AS differing_rows
FROM (
    (SELECT * FROM original_q7 EXCEPT ALL SELECT * FROM tuned_q7)
    UNION ALL
    (SELECT * FROM tuned_q7 EXCEPT ALL SELECT * FROM original_q7)
) AS differences;

SELECT 'Q8' AS query, COUNT(*) AS differing_rows
FROM (
    (SELECT * FROM original_q8 EXCEPT ALL SELECT * FROM tuned_q8)
    UNION ALL
    (SELECT * FROM tuned_q8 EXCEPT ALL SELECT * FROM original_q8)
) AS differences;

COMMIT;
