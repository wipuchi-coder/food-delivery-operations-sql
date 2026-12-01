-- Q1. Crecimiento interanual por ciudad
-- Pregunta de negocio: ¿Cómo cambian los ingresos y los pedidos completados frente al año anterior?
-- Técnicas SQL: CTE, agregación anual, calendario de años, LAG y NULLIF.
-- Interpretación esperada: solo los pedidos Delivered generan ingresos. Un año
-- sin actividad tiene volumen cero; sin base comparable, el crecimiento es NULL.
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


-- Q2. Los tres primeros puestos por ciudad
-- Pregunta de negocio: ¿Qué restaurantes lideran por ticket y calificación?
-- Técnicas SQL: HAVING, AVG, COUNT de calificaciones y DENSE_RANK.
-- Interpretación esperada: con 30 o más pedidos completados, manda el ticket
-- promedio y la calificación desempata. Se conservan los empates de puesto.
WITH restaurant_metrics AS (
    SELECT
        r.restaurant_id,
        r.restaurant_name,
        c.city_id,
        c.city_name,
        COUNT(*) AS completed_orders,
        AVG(f.order_amount) AS avg_ticket,
        AVG(f.rating_given) AS avg_rating,
        COUNT(f.rating_given) AS rating_count
    FROM public.fact_delivery_orders AS f
    JOIN public.dim_restaurant AS r USING (restaurant_id)
    JOIN public.dim_city AS c ON c.city_id = r.city_id
    WHERE f.is_completed
    GROUP BY r.restaurant_id, r.restaurant_name, c.city_id, c.city_name
    HAVING COUNT(*) >= 30
),
ranked AS (
    SELECT *,
        DENSE_RANK() OVER (
            PARTITION BY city_name, city_id
            ORDER BY avg_ticket DESC, avg_rating DESC NULLS LAST
        ) AS city_rank
    FROM restaurant_metrics
)
SELECT
    city_name,
    city_rank,
    restaurant_id,
    restaurant_name,
    completed_orders,
    ROUND(avg_ticket, 2) AS avg_ticket,
    ROUND(avg_rating, 2) AS avg_rating,
    rating_count
FROM ranked
WHERE city_rank <= 3
ORDER BY city_name, city_id, city_rank, restaurant_id;


-- Q3. Precio y demanda observada
-- Pregunta de negocio: ¿Cómo se comportan los pedidos según el nivel de precio?
-- Técnicas SQL: GROUP BY, agregaciones condicionales, COUNT DISTINCT y NULLIF.
-- Interpretación esperada: el volumen y las cancelaciones incluyen todo el
-- universo de pedidos; los promedios usan mediciones disponibles. La comparación
-- describe una asociación, sin estimar elasticidad causal.
SELECT
    COALESCE(r.price_tier, 'Unknown') AS price_tier,
    COUNT(DISTINCT f.restaurant_id) AS restaurants_with_orders,
    COUNT(*) AS total_orders,
    ROUND(COUNT(*)::numeric / NULLIF(COUNT(DISTINCT f.restaurant_id), 0), 2) AS orders_per_restaurant,
    ROUND(AVG(f.rating_given), 2) AS avg_rating,
    ROUND(AVG(f.delivery_time_mins), 2) AS avg_delivery_mins,
    ROUND(100.0 * COUNT(*) FILTER (WHERE f.order_status = 'Cancelled') / COUNT(*), 2) AS cancellation_pct
FROM public.fact_delivery_orders AS f
JOIN public.dim_restaurant AS r USING (restaurant_id)
GROUP BY r.price_range, r.price_tier
ORDER BY r.price_range NULLS LAST;


-- Q4. Nichos de cocina por región
-- Pregunta de negocio: ¿Qué cocinas registran más pedidos por restaurante disponible?
-- Técnicas SQL: preagregación por restaurante, LEFT JOIN de demanda y DENSE_RANK.
-- Interpretación esperada: un ratio alto señala una categoría a investigar. La
-- oferta es el catálogo con entrega en línea, incluso si no registró pedidos.
-- Cada pedido completado cuenta para todas las cocinas del restaurante.
WITH demand AS (
    SELECT restaurant_id, COUNT(*) AS completed_orders
    FROM public.fact_delivery_orders
    WHERE is_completed
    GROUP BY restaurant_id
),
cuisine_metrics AS (
    SELECT
        c.region,
        rc.cuisine_name,
        COUNT(*) AS available_restaurants,
        SUM(COALESCE(d.completed_orders, 0)) AS completed_orders
    FROM public.stg_restaurant_cuisines AS rc
    JOIN public.dim_restaurant AS r USING (restaurant_id)
    JOIN public.dim_city AS c ON c.city_id = r.city_id
    LEFT JOIN demand AS d USING (restaurant_id)
    WHERE r.has_online_delivery
    GROUP BY c.region, rc.cuisine_name
),
ratios AS (
    SELECT *, completed_orders / available_restaurants AS orders_per_restaurant
    FROM cuisine_metrics
)
SELECT
    region,
    DENSE_RANK() OVER (PARTITION BY region ORDER BY orders_per_restaurant DESC) AS region_rank,
    cuisine_name,
    available_restaurants,
    completed_orders,
    ROUND(orders_per_restaurant, 2) AS orders_per_restaurant
FROM ratios
ORDER BY region, region_rank, cuisine_name;


-- Q5. Subtotales de ingresos y operación
-- Pregunta de negocio: ¿Dónde se concentran los ingresos y las cancelaciones?
-- Técnicas SQL: ROLLUP, GROUPING, FILTER y una ventana para el total de plataforma.
-- Interpretación esperada: los ingresos usan pedidos completados; volumen y tasa
-- de cancelación usan todos los pedidos. Las participaciones usan el total general.
WITH rollup_metrics AS (
    SELECT
        c.region,
        c.city_name,
        GROUPING(c.region, c.city_name) AS grouping_level,
        COALESCE(SUM(f.order_amount) FILTER (WHERE f.is_completed), 0.00) AS revenue,
        COUNT(*) AS total_orders,
        COUNT(*) FILTER (WHERE f.order_status = 'Cancelled') AS cancelled_orders
    FROM public.fact_delivery_orders AS f
    JOIN public.dim_city AS c USING (city_id)
    GROUP BY ROLLUP(c.region, c.city_name)
),
with_platform_total AS (
    SELECT *, MAX(revenue) FILTER (WHERE grouping_level = 3) OVER () AS platform_revenue
    FROM rollup_metrics
)
SELECT
    CASE grouping_level WHEN 3 THEN 'Total general' WHEN 1 THEN 'Región' ELSE 'Ciudad' END AS scope,
    region,
    city_name,
    revenue,
    ROUND(100.0 * revenue / NULLIF(platform_revenue, 0), 2) AS platform_revenue_share_pct,
    total_orders,
    ROUND(100.0 * cancelled_orders / NULLIF(total_orders, 0), 2) AS cancellation_pct
FROM with_platform_total
ORDER BY (grouping_level = 3), region NULLS LAST, grouping_level, city_name;


-- Q6. Concentración de ingresos y umbral del 80%
-- Pregunta de negocio: ¿Qué proporción del catálogo genera al menos el 80% de los ingresos?
-- Técnicas SQL: LEFT JOIN, SUM acumulado con marco ROWS y agregados de ventana.
-- Interpretación esperada: el grupo incluye el restaurante que cruza el umbral.
-- El denominador incluye todo el catálogo, también restaurantes sin ingresos.
WITH revenue_by_restaurant AS (
    SELECT
        r.restaurant_id,
        r.restaurant_name,
        COALESCE(SUM(f.order_amount), 0.00) AS revenue
    FROM public.dim_restaurant AS r
    LEFT JOIN public.fact_delivery_orders AS f ON f.restaurant_id = r.restaurant_id AND f.is_completed
    GROUP BY r.restaurant_id, r.restaurant_name
),
running_revenue AS (
    SELECT *,
        ROW_NUMBER() OVER revenue_order AS revenue_rank,
        SUM(revenue) OVER (revenue_order ROWS UNBOUNDED PRECEDING) AS cumulative_revenue,
        SUM(revenue) OVER () AS platform_revenue
    FROM revenue_by_restaurant
    WINDOW revenue_order AS (ORDER BY revenue DESC, restaurant_id)
),
threshold AS (
    SELECT *,
        platform_revenue > 0 AND cumulative_revenue - revenue < 0.80 * platform_revenue AS in_top_80
    FROM running_revenue
)
SELECT
    revenue_rank,
    restaurant_id,
    restaurant_name,
    revenue,
    ROUND(100.0 * cumulative_revenue / NULLIF(platform_revenue, 0), 2) AS cumulative_revenue_pct,
    in_top_80,
    COUNT(*) FILTER (WHERE in_top_80) OVER () AS restaurants_for_80,
    ROUND(100.0 * COUNT(*) FILTER (WHERE in_top_80) OVER () / COUNT(*) OVER (), 2) AS restaurant_share_for_80_pct
FROM threshold
ORDER BY revenue_rank;


-- Q7. Frecuencia de compra de usuarios recurrentes
-- Pregunta de negocio: ¿Cada cuántos días vuelven a comprar los usuarios recurrentes?
-- Técnicas SQL: LAG, EXTRACT EPOCH, HAVING y NTILE(4).
-- Interpretación esperada: usuarios con dos o más pedidos completados. El cuartil
-- 1 reúne a quienes más pedidos hicieron; los días se promedian primero por usuario.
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


-- Q8. Retrasos y recompra en 30 días
-- Pregunta de negocio: ¿Cómo varían la calificación y la recompra según la puntualidad?
-- Técnicas SQL: LEAD, ventana de observación, FILTER y agregación por cohorte.
-- Interpretación esperada: se comparan entregas con tiempo medido y seguimiento
-- completo de 30 días. La próxima compra es el siguiente pedido no cancelado.
-- Los estados Delivered y Delayed entran en la secuencia. La comparación es descriptiva.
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
