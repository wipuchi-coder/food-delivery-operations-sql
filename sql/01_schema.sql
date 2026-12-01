CREATE TABLE public.cities (
    city_id bigint PRIMARY KEY,
    city_name varchar NOT NULL UNIQUE,
    region varchar NOT NULL
);

COMMENT ON TABLE public.cities IS 'Catálogo de ciudades del marketplace.';
COMMENT ON COLUMN public.cities.city_id IS 'Identificador de la ciudad.';
COMMENT ON COLUMN public.cities.city_name IS 'Nombre único de la ciudad en el catálogo.';
COMMENT ON COLUMN public.cities.region IS 'Región a la que pertenece la ciudad.';

CREATE TABLE public.restaurants (
    restaurant_id bigint PRIMARY KEY,
    restaurant_name varchar NOT NULL,
    city_id bigint NOT NULL REFERENCES public.cities (city_id),
    cuisines text NOT NULL,
    price_range integer CONSTRAINT restaurants_price_range_check
        CHECK (price_range BETWEEN 1 AND 4),
    has_online_delivery boolean NOT NULL DEFAULT TRUE,
    avg_rating numeric(3,2) CONSTRAINT restaurants_avg_rating_check
        CHECK (avg_rating BETWEEN 0.00 AND 5.00),
    votes_count integer CONSTRAINT restaurants_votes_count_check
        CHECK (votes_count >= 0)
);

COMMENT ON TABLE public.restaurants IS 'Restaurantes y atributos publicados en el marketplace.';
COMMENT ON COLUMN public.restaurants.restaurant_id IS 'Identificador del restaurante.';
COMMENT ON COLUMN public.restaurants.restaurant_name IS 'Nombre publicado del restaurante.';
COMMENT ON COLUMN public.restaurants.city_id IS 'Ciudad donde opera el restaurante.';
COMMENT ON COLUMN public.restaurants.cuisines IS 'Texto de origen con los tipos de cocina separados por comas.';
COMMENT ON COLUMN public.restaurants.price_range IS 'Categoría de precio de 1 a 4, si se conoce.';
COMMENT ON COLUMN public.restaurants.has_online_delivery IS 'Indica si el restaurante ofrece entrega mediante pedidos en línea.';
COMMENT ON COLUMN public.restaurants.avg_rating IS 'Calificación promedio publicada de 0 a 5, si se conoce.';
COMMENT ON COLUMN public.restaurants.votes_count IS 'Número de votos publicados, si se conoce.';

CREATE TABLE public.users (
    user_id bigint PRIMARY KEY,
    city_id bigint NOT NULL REFERENCES public.cities (city_id),
    signup_date date NOT NULL,
    user_segment varchar CONSTRAINT users_segment_check
        CHECK (user_segment IN ('Regular', 'Plus', 'Corporate'))
);

COMMENT ON TABLE public.users IS 'Usuarios registrados en el marketplace.';
COMMENT ON COLUMN public.users.user_id IS 'Identificador del usuario.';
COMMENT ON COLUMN public.users.city_id IS 'Ciudad asociada a la cuenta del usuario.';
COMMENT ON COLUMN public.users.signup_date IS 'Fecha de alta del usuario.';
COMMENT ON COLUMN public.users.user_segment IS 'Segmento comercial asignado al usuario, si se conoce.';

CREATE TABLE public.delivery_orders (
    order_id bigint PRIMARY KEY,
    restaurant_id bigint NOT NULL REFERENCES public.restaurants (restaurant_id),
    user_id bigint NOT NULL REFERENCES public.users (user_id),
    order_ts timestamptz NOT NULL,
    order_status varchar NOT NULL CONSTRAINT delivery_orders_status_check
        CHECK (order_status IN ('Delivered', 'Cancelled', 'Delayed')),
    order_amount numeric(10,2) NOT NULL CONSTRAINT delivery_orders_amount_check
        CHECK (order_amount > 0 AND order_amount <> 'NaN'::numeric),
    items_quantity integer NOT NULL CONSTRAINT delivery_orders_items_quantity_check
        CHECK (items_quantity >= 1),
    delivery_time_mins integer CONSTRAINT delivery_orders_delivery_time_check
        CHECK (delivery_time_mins > 0),
    rating_given numeric(3,2) CONSTRAINT delivery_orders_rating_check
        CHECK (rating_given BETWEEN 1.00 AND 5.00)
);

COMMENT ON TABLE public.delivery_orders IS 'Un registro por pedido realizado en el marketplace.';
COMMENT ON COLUMN public.delivery_orders.order_id IS 'Identificador del pedido.';
COMMENT ON COLUMN public.delivery_orders.restaurant_id IS 'Restaurante al que se hizo el pedido.';
COMMENT ON COLUMN public.delivery_orders.user_id IS 'Usuario que realizó el pedido.';
COMMENT ON COLUMN public.delivery_orders.order_ts IS 'Instante en que se realizó el pedido.';
COMMENT ON COLUMN public.delivery_orders.order_status IS 'Estado registrado del pedido.';
COMMENT ON COLUMN public.delivery_orders.order_amount IS 'Importe total positivo del pedido, con dos decimales.';
COMMENT ON COLUMN public.delivery_orders.items_quantity IS 'Cantidad total de artículos incluidos en el pedido.';
COMMENT ON COLUMN public.delivery_orders.delivery_time_mins IS 'Tiempo de entrega en minutos, si está disponible.';
COMMENT ON COLUMN public.delivery_orders.rating_given IS 'Calificación del pedido de 1 a 5 o NULL cuando no está disponible.';
