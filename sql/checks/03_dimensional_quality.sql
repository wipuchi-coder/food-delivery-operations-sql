-- Conciliación de hechos con staging antes y después de unir las dimensiones.
WITH staging AS (
    SELECT COUNT(*) AS row_count, COALESCE(SUM(order_amount), 0.00) AS total_amount
    FROM public.stg_delivery_orders
),
facts AS (
    SELECT COUNT(*) AS row_count, COALESCE(SUM(order_amount), 0.00) AS total_amount
    FROM public.fact_delivery_orders
),
joined AS (
    SELECT
        COUNT(*) AS row_count,
        COUNT(DISTINCT f.order_id) AS distinct_orders,
        COALESCE(SUM(f.order_amount), 0.00) AS total_amount,
        COUNT(*) FILTER (WHERE d.date_key IS NULL) AS missing_dates,
        COUNT(*) FILTER (WHERE c.city_id IS NULL) AS missing_cities,
        COUNT(*) FILTER (WHERE r.restaurant_id IS NULL) AS missing_restaurants,
        COUNT(*) FILTER (WHERE u.user_id IS NULL) AS missing_users
    FROM public.fact_delivery_orders AS f
    LEFT JOIN public.dim_date AS d ON d.date_key = f.date_key
    LEFT JOIN public.dim_city AS c ON c.city_id = f.city_id
    LEFT JOIN public.dim_restaurant AS r ON r.restaurant_id = f.restaurant_id
    LEFT JOIN public.dim_user AS u ON u.user_id = f.user_id
)
SELECT
    s.row_count AS staging_rows,
    f.row_count AS fact_rows,
    j.row_count AS joined_rows,
    j.distinct_orders,
    j.row_count - j.distinct_orders AS extra_join_rows,
    j.missing_dates,
    j.missing_cities,
    j.missing_restaurants,
    j.missing_users,
    s.total_amount AS staging_amount,
    f.total_amount AS fact_amount,
    j.total_amount AS joined_amount,
    j.total_amount - s.total_amount AS amount_delta,
    s.row_count = f.row_count AND f.row_count = j.row_count
        AND j.row_count = j.distinct_orders AS row_counts_match,
    s.total_amount = f.total_amount AND f.total_amount = j.total_amount AS amounts_match
FROM staging AS s
CROSS JOIN facts AS f
CROSS JOIN joined AS j;

SELECT
    COUNT(*) AS restaurant_rows,
    COUNT(DISTINCT restaurant_id) AS distinct_restaurants
FROM public.dim_restaurant;
