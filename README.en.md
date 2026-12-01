> 🌐 **Language / Idioma:** [🇪🇸 Español](README.md) | [🇺🇸 English](README.en.md)

# Food Delivery Marketplace & Restaurant Operations Analytics

A PostgreSQL 16 portfolio project that turns marketplace orders into a BI model for tracking city growth, restaurant performance, cuisine supply, and repeat purchasing. The domain is inspired by Zomato / Dishcover Food Delivery. The reproducible demo uses synthetic orders generated with seed 42 and covers 2023–2026.

## Business Problem & Architecture

Marketplace operators need to know where demand is growing, where restaurant supply may be stretched, and how delivery performance relates to customer experience. The pipeline loads CSV or synthetic records into validated relational tables, standardizes them in staging, and publishes a star schema with one fact row per order.

```mermaid
erDiagram
    dim_date ||..o{ fact_delivery_orders : "dates"
    dim_city ||..o{ fact_delivery_orders : "locates"
    dim_restaurant ||..o{ fact_delivery_orders : "fulfills"
    dim_user ||..o{ fact_delivery_orders : "places"

    dim_date {
        integer date_key PK
        date full_date
        integer year
        integer month
    }
    dim_city {
        bigint city_id PK
        varchar city_name
        varchar region
    }
    dim_restaurant {
        bigint restaurant_id PK
        varchar restaurant_name
        text primary_cuisine
        text price_tier
    }
    dim_user {
        bigint user_id PK
        date signup_date
        varchar user_segment
    }
    fact_delivery_orders {
        bigint order_id PK
        integer date_key FK
        bigint city_id FK
        bigint restaurant_id FK
        bigint user_id FK
        numeric order_amount
        boolean is_completed
        boolean is_late_delivery
    }
```

The diagram shows logical keys for BI relationships. The analytics layer uses views, while PostgreSQL enforces integrity in the underlying tables. The order's city is the restaurant's city. Calendar dates use UTC.

## Data Engineering Highlights

- **Transactional ingestion.** A Python loader uses psycopg COPY in dependency order. A constraint violation rolls back the entire load. The seeded demo generates 15 cities, 500 restaurants, 10,000 users, and 120,000 orders.
- **Cuisine normalization.** The source preserves its comma-separated cuisine field. `stg_restaurant_cuisines` splits, trims, title-cases, and deduplicates it into one row per restaurant and cuisine. The restaurant dimension stays at one row per restaurant and retains the first clean cuisine in source order.
- **Exact reconciliation.** Staging, the fact view, and the fact left-joined to all four dimensions each returned **120,000 orders** and **73,686,754.53** in gross order amount. No orders were duplicated or missing a dimension. Orders marked `Delivered` account for **64,800,366.69**. The amounts use the demo's monetary units.
- **Explicit metric definitions.** Revenue uses `Delivered` orders. The cancellation rate uses all orders. A late delivery has a measured duration above 45 minutes; timing comparisons exclude rows without a measurement.

## Key Business Insights

| Observation | Result from the synthetic data |
| --- | --- |
| Revenue concentration | **320 of 500 restaurants (64.00%)** generated **80.14%** of completed-order revenue. |
| Delivery experience | Average rating fell from **4.38** for on-time deliveries to **3.88** for late deliveries. |
| Repeat purchase | The 30-day rate was **28.82%** after on-time deliveries and **28.69%** after late deliveries, among orders with a complete observation window. |
| Regional concentration | Maharashtra contributed **21.06%** of completed-order revenue. |
| Cuisine demand | Fast Food led Karnataka at **243.21 completed orders per available restaurant**. |

These are descriptive findings from a simulation. The [executive summary](docs/insights_summary.md) provides real query outputs for all eight analyses, their denominators, and their limitations.

## SQL Performance Tuning (EXPLAIN ANALYZE)

The baseline survey timed all eight queries and selected Q8, Q1, and Q7 by median execution time. Each benchmark phase used one warm-up and three measured runs on PostgreSQL 16.16. Scan types refer to `delivery_orders`.

| Query | Baseline | Original + indexes | Rewrite + indexes | Change vs. baseline |
| --- | --- | --- | --- | --- |
| Q1 · YoY growth | 415.749 ms · Seq Scan | 460.834 ms · Seq Scan | 94.224 ms · Seq Scan | −77.3% |
| Q7 · Purchase frequency | 355.024 ms · Seq Scan | 349.512 ms · Seq Scan | 94.134 ms · Index Only Scan | −73.5% |
| Q8 · Late delivery and repeat purchase | 468.576 ms · Seq Scan | 485.740 ms · Seq Scan | 117.979 ms · Seq Scan + Index Only Scan | −74.8% |

The original SQL kept the same plans after indexing. The Q1 rewrite buckets orders by UTC year directly and still favors sequential scans. The Q7 and Q8 rewrites use the covering user/time index for their chronological windows and eliminate temporary reads and writes. Shared block reads were zero throughout the warm-cache benchmark. The tuning script records shared hits, temporary I/O, and the cost of carrying extra indexes. Two-way `EXCEPT ALL` checks confirmed that the rewrites returned the same results as the originals on this dataset.

## Quickstart (3 Commands)

From the repository root on macOS, Linux, or WSL, with Docker Compose v2, Python 3, and a fresh project database:

```sh
docker compose up -d --wait
sh scripts/bootstrap.sh
docker compose exec -T db psql -X -U portfolio -d portfolio -v ON_ERROR_STOP=1 -f - < sql/04_business_queries.sql
```

Bootstrap creates a local virtual environment, installs psycopg, applies the schema, loads the demo, and builds the staging and dimensional views. The Docker volume persists the database between runs. Run bootstrap once per fresh database. The Compose service binds to `127.0.0.1:5432` by default. Export `POSTGRES_PORT` and `POSTGRES_PASSWORD` in your shell if you override them so both Compose and the loader receive the same values.

To run the reconciliation and performance benchmark on the loaded demo:

```sh
docker compose exec -T db psql -X -U portfolio -d portfolio -v ON_ERROR_STOP=1 -f - < sql/checks/03_dimensional_quality.sql
docker compose exec -T db psql -X -U portfolio -d portfolio -v ON_ERROR_STOP=1 -f - < sql/05_performance.sql
```

For a CSV load, apply [the base schema](sql/01_schema.sql) to a fresh database, install [the Python dependency](requirements.txt), and run `python scripts/load_data.py` without `--mock`. Place `cities.csv`, `restaurants.csv`, `users.csv`, and `delivery_orders.csv` in `data/raw/`. The loader reads the files it finds in dependency order with UTF-8 encoding, comma separators, and headers matching the target table. Quote text containing commas, leave optional fields empty for SQL NULL, and supply an explicit time zone for order timestamps. Apply the staging and dimensional SQL afterward.

## Repository Guide

| Path | Purpose |
| --- | --- |
| [sql/01_schema.sql](sql/01_schema.sql) | Relational tables, foreign keys, constraints, and column documentation |
| [sql/02_cleaning_views.sql](sql/02_cleaning_views.sql) | Staging views and normalized restaurant cuisines |
| [sql/03_dimensional_model.sql](sql/03_dimensional_model.sql) | Four dimensions and the order fact view |
| [sql/04_business_queries.sql](sql/04_business_queries.sql) | Eight business analyses |
| [sql/05_performance.sql](sql/05_performance.sql) | Index definitions, benchmark plans, and optimized alternatives |
| [sql/checks/03_dimensional_quality.sql](sql/checks/03_dimensional_quality.sql) | Row count, dimensional coverage, and monetary reconciliation |
| [docs/erd.md](docs/erd.md) | Relational model and business keys |
