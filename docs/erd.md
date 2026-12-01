# Diagrama entidad-relación

```mermaid
erDiagram
    cities ||..o{ restaurants : "ubica"
    cities ||..o{ users : "agrupa"
    restaurants ||..o{ delivery_orders : "recibe"
    users ||..o{ delivery_orders : "realiza"

    cities {
        bigint city_id PK
        varchar city_name UK "NOT NULL"
        varchar region "NOT NULL"
    }
    restaurants {
        bigint restaurant_id PK
        varchar restaurant_name "NOT NULL"
        bigint city_id FK "NOT NULL"
        text cuisines "NOT NULL, lista separada por comas"
        integer price_range "NULL o 1 a 4"
        boolean has_online_delivery "NOT NULL, DEFAULT TRUE"
        numeric avg_rating "NUMERIC(3,2), NULL o 0 a 5"
        integer votes_count "NULL o mayor o igual a 0"
    }
    users {
        bigint user_id PK
        bigint city_id FK "NOT NULL"
        date signup_date "NOT NULL"
        varchar user_segment "NULL, Regular, Plus o Corporate"
    }
    delivery_orders {
        bigint order_id PK
        bigint restaurant_id FK "NOT NULL"
        bigint user_id FK "NOT NULL"
        timestamptz order_ts "NOT NULL"
        varchar order_status "NOT NULL, Delivered, Cancelled o Delayed"
        numeric order_amount "NUMERIC(10,2), NOT NULL, mayor a 0"
        integer items_quantity "NOT NULL, mayor o igual a 1"
        integer delivery_time_mins "NULL o mayor a 0"
        numeric rating_given "NUMERIC(3,2), NULL o 1 a 5"
    }
```

Cada restaurante y usuario pertenece a una ciudad. Cada pedido pertenece a un restaurante y a un usuario. Una ciudad, un restaurante o un usuario pueden existir antes de tener registros relacionados.

`restaurants.cuisines` conserva una lista del origen en un campo de texto. Si se trata cada tipo de cocina como un dato independiente, esa lista es una excepción a la primera forma normal. Para normalizarla se necesitarían un catálogo de cocinas y una tabla de relación con restaurantes.
