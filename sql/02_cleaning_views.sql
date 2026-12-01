CREATE OR REPLACE VIEW public.stg_cities AS
SELECT
    city_id,
    COALESCE(NULLIF(INITCAP(TRIM(city_name)), ''), 'Sin nombre') AS city_name,
    COALESCE(NULLIF(INITCAP(TRIM(region)), ''), 'Sin región') AS region
FROM public.cities;

CREATE OR REPLACE VIEW public.stg_restaurants AS
SELECT
    r.restaurant_id,
    COALESCE(NULLIF(INITCAP(TRIM(r.restaurant_name)), ''), 'Sin nombre') AS restaurant_name,
    r.city_id,
    r.price_range,
    r.has_online_delivery,
    r.avg_rating,
    r.votes_count
FROM public.restaurants AS r
JOIN public.stg_cities AS c ON c.city_id = r.city_id;

CREATE OR REPLACE VIEW public.stg_users AS
SELECT
    u.user_id,
    u.city_id,
    u.signup_date,
    NULLIF(INITCAP(TRIM(u.user_segment)), '') AS user_segment
FROM public.users AS u
JOIN public.stg_cities AS c ON c.city_id = u.city_id;

CREATE OR REPLACE VIEW public.stg_delivery_orders AS
SELECT
    o.order_id,
    o.restaurant_id,
    o.user_id,
    o.order_ts,
    INITCAP(TRIM(o.order_status)) AS order_status,
    o.order_amount,
    o.items_quantity,
    CASE WHEN o.order_status <> 'Cancelled' THEN o.delivery_time_mins END AS delivery_time_mins,
    CASE WHEN o.order_status <> 'Cancelled' THEN o.rating_given END AS rating_given
FROM public.delivery_orders AS o
JOIN public.stg_restaurants AS r ON r.restaurant_id = o.restaurant_id
JOIN public.stg_users AS u ON u.user_id = o.user_id;

CREATE OR REPLACE VIEW public.stg_restaurant_cuisines AS
SELECT DISTINCT
    r.restaurant_id,
    INITCAP(TRIM(parts.cuisine)) AS cuisine_name
FROM public.restaurants AS r
JOIN public.stg_restaurants AS clean ON clean.restaurant_id = r.restaurant_id
CROSS JOIN LATERAL regexp_split_to_table(r.cuisines, ',') AS parts(cuisine)
WHERE NULLIF(TRIM(parts.cuisine), '') IS NOT NULL;
