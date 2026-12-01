CREATE OR REPLACE VIEW public.dim_date AS
WITH date_bounds AS (
    SELECT
        MIN((order_ts AT TIME ZONE 'UTC')::date) AS first_date,
        MAX((order_ts AT TIME ZONE 'UTC')::date) AS last_date
    FROM public.stg_delivery_orders
),
calendar AS (
    SELECT b.first_date + days.day_offset AS full_date
    FROM date_bounds AS b
    CROSS JOIN LATERAL generate_series(0, b.last_date - b.first_date) AS days(day_offset)
)
SELECT
    TO_CHAR(full_date, 'YYYYMMDD')::integer AS date_key,
    full_date,
    EXTRACT(YEAR FROM full_date)::integer AS year,
    EXTRACT(QUARTER FROM full_date)::integer AS quarter,
    EXTRACT(MONTH FROM full_date)::integer AS month,
    TO_CHAR(full_date, 'FMMonth') AS month_name,
    EXTRACT(ISODOW FROM full_date)::integer AS day_of_week,
    EXTRACT(ISODOW FROM full_date) IN (6, 7) AS is_weekend
FROM calendar;

CREATE OR REPLACE VIEW public.dim_city AS
SELECT city_id, city_name, region
FROM public.stg_cities;

CREATE OR REPLACE VIEW public.dim_restaurant AS
SELECT
    r.restaurant_id,
    r.restaurant_name,
    r.city_id,
    cuisine_list.cuisines,
    cuisine_list.primary_cuisine,
    r.price_range,
    CASE
        WHEN r.price_range = 1 THEN 'Budget'
        WHEN r.price_range = 2 THEN 'Mid-Range'
        WHEN r.price_range = 3 THEN 'Premium'
        WHEN r.price_range = 4 THEN 'Luxury'
    END AS price_tier,
    r.has_online_delivery,
    r.avg_rating,
    r.votes_count
FROM public.stg_restaurants AS r
JOIN public.restaurants AS source ON source.restaurant_id = r.restaurant_id
-- La fuente conserva el orden de aparición. El agregado devuelve una fila por restaurante.
CROSS JOIN LATERAL (
    SELECT
        STRING_AGG(cuisine_name, ', ' ORDER BY first_position) AS cuisines,
        (ARRAY_AGG(cuisine_name ORDER BY first_position))[1] AS primary_cuisine
    FROM (
        SELECT
            INITCAP(TRIM(parts.cuisine)) AS cuisine_name,
            MIN(parts.position) AS first_position
        FROM regexp_split_to_table(source.cuisines, ',')
            WITH ORDINALITY AS parts(cuisine, position)
        WHERE NULLIF(TRIM(parts.cuisine), '') IS NOT NULL
        GROUP BY INITCAP(TRIM(parts.cuisine))
    ) AS ordered_cuisines
) AS cuisine_list;

CREATE OR REPLACE VIEW public.dim_user AS
SELECT
    user_id,
    city_id,
    signup_date,
    user_segment,
    EXTRACT(YEAR FROM signup_date)::integer AS signup_year
FROM public.stg_users;

CREATE OR REPLACE VIEW public.fact_delivery_orders AS
SELECT
    o.order_id,
    TO_CHAR(o.order_ts AT TIME ZONE 'UTC', 'YYYYMMDD')::integer AS date_key,
    o.restaurant_id,
    o.user_id,
    r.city_id,
    o.order_ts,
    o.order_status,
    o.order_amount,
    o.items_quantity,
    o.delivery_time_mins,
    o.rating_given,
    o.order_status = 'Delivered' AS is_completed,
    COALESCE(o.delivery_time_mins > 45, FALSE) AS is_late_delivery
FROM public.stg_delivery_orders AS o
JOIN public.stg_restaurants AS r ON r.restaurant_id = o.restaurant_id;

COMMENT ON VIEW public.fact_delivery_orders IS 'Una fila por pedido. La ciudad corresponde al restaurante.';
COMMENT ON COLUMN public.fact_delivery_orders.date_key IS 'Fecha UTC del pedido en formato entero YYYYMMDD.';
COMMENT ON COLUMN public.fact_delivery_orders.is_late_delivery IS 'Verdadero si el tiempo medido supera 45 minutos. Falso si falta el tiempo.';
COMMENT ON COLUMN public.dim_date.day_of_week IS 'Día ISO de la semana, del lunes (1) al domingo (7).';
COMMENT ON COLUMN public.dim_restaurant.primary_cuisine IS 'Primera cocina no vacía en el orden original.';
