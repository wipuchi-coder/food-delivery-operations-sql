"""Carga CSV o genera datos reproducibles para el marketplace."""
import argparse
import csv
import os
from collections import defaultdict
from datetime import date, datetime, time, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from random import Random

import psycopg
from psycopg import sql

RAW_DIR = Path(__file__).resolve().parents[1] / "data" / "raw"

# El orden permite cargar primero las tablas referenciadas.
COLUMNS = {
    "cities": ("city_id", "city_name", "region"),
    "restaurants": (
        "restaurant_id", "restaurant_name", "city_id", "cuisines", "price_range",
        "has_online_delivery", "avg_rating", "votes_count",
    ),
    "users": ("user_id", "city_id", "signup_date", "user_segment"),
    "delivery_orders": (
        "order_id", "restaurant_id", "user_id", "order_ts", "order_status",
        "order_amount", "items_quantity", "delivery_time_mins", "rating_given",
    ),
}
NULLABLE = {
    "price_range", "avg_rating", "votes_count", "user_segment",
    "delivery_time_mins", "rating_given",
}

CITIES = (
    ("Mumbai", "Maharashtra"), ("Pune", "Maharashtra"), ("Nagpur", "Maharashtra"),
    ("New Delhi", "Delhi"), ("Bengaluru", "Karnataka"), ("Mysuru", "Karnataka"),
    ("Chennai", "Tamil Nadu"), ("Coimbatore", "Tamil Nadu"),
    ("Hyderabad", "Telangana"), ("Kolkata", "West Bengal"),
    ("Jaipur", "Rajasthan"), ("Ahmedabad", "Gujarat"), ("Surat", "Gujarat"),
    ("Lucknow", "Uttar Pradesh"), ("Kochi", "Kerala"),
)
CUISINES = (
    "North Indian", "South Indian", "Chinese", "Fast Food", "Biryani",
    "Mughlai", "Bengali", "Street Food", "Bakery", "Desserts", "Continental",
)


def mock_rows(seed):
    rng = Random(seed)
    cities = [
        (city_id, f" {name.upper()} ", f" {region.lower()} ")
        for city_id, (name, region) in enumerate(CITIES, 1)
    ]

    restaurants = []
    active_by_city = defaultdict(list)
    for restaurant_id in range(1, 501):
        city_id = (restaurant_id - 1) % len(cities) + 1
        brand = rng.choice(("Spice Route", "Tandoor House", "Urban Kitchen", "Masala Table"))
        cuisines = ", ".join(
            rng.choice((name.lower(), name.upper(), name))
            for name in rng.sample(CUISINES, rng.choice((1, 2, 2, 3, 4)))
        )
        if restaurant_id == 1:
            cuisines = " north indian , chinese,Fast Food , CHINESE, "
        price_range = rng.choices((1, 2, 3, 4), weights=(24, 43, 25, 8))[0]
        online = restaurant_id <= len(cities) or rng.random() < 0.90
        votes = int(rng.lognormvariate(4.5, 1.0))
        rating = Decimal(rng.randrange(285, 496)).scaleb(-2)
        restaurants.append((
            restaurant_id, f" {brand} {restaurant_id} ", city_id, f" {cuisines} ",
            price_range, online, rating, votes,
        ))
        if online:
            active_by_city[city_id].append((restaurant_id, price_range))

    users = [
        (
            user_id, rng.randint(1, len(cities)),
            date(2021, 1, 1) + timedelta(days=rng.randrange(1826)),
            rng.choices(("Regular", "Plus", "Corporate"), weights=(75, 20, 5))[0],
        )
        for user_id in range(1, 10_001)
    ]

    def orders():
        period_start = datetime(2023, 1, 1, tzinfo=timezone.utc)
        period_end = datetime(2027, 1, 1, tzinfo=timezone.utc)
        for order_id in range(1, 120_001):
            user_id, city_id, signup, segment = rng.choice(users)
            restaurant_id, price_range = rng.choice(active_by_city[city_id])
            earliest = max(period_start, datetime.combine(signup, time(), timezone.utc))
            order_ts = earliest + timedelta(
                seconds=rng.randrange(int((period_end - earliest).total_seconds()))
            )
            status = rng.choices(
                ("Delivered", "Cancelled", "Delayed"), weights=(88, 5, 7)
            )[0]
            quantity = rng.choices((1, 2, 3, 4, 5, 6), weights=(21, 32, 24, 13, 7, 3))[0]
            if segment == "Corporate":
                quantity += rng.randint(1, 4)
            unit_price_cents = rng.randint(8500, 18000) + 6500 * (price_range - 1)
            amount = Decimal(quantity * unit_price_cents + rng.randint(1500, 5000)).scaleb(-2)
            delivery_time = None
            rating = None
            if status != "Cancelled":
                delivery_time = rng.randint(18, 49) if status == "Delivered" else rng.randint(50, 105)
                if rng.random() < 0.53:
                    rating = rng.choices(
                        (1, 2, 3, 4, 5),
                        weights=(1, 3, 9, 31, 56) if status == "Delivered" else (12, 19, 31, 26, 12),
                    )[0]
            yield order_id, restaurant_id, user_id, order_ts, status, amount, quantity, delivery_time, rating

    return dict(cities=cities, restaurants=restaurants, users=users, delivery_orders=orders())


def csv_rows(path, columns):
    with path.open(encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source, strict=True)
        headers = reader.fieldnames or []
        if len(headers) != len(columns) or set(headers) != set(columns):
            raise ValueError(f"{path.name}: encabezado esperado: {', '.join(columns)}")
        for row in reader:
            if None in row or any(value is None for value in row.values()):
                raise ValueError(f"{path.name}:{reader.line_num}: cantidad de campos incorrecta")
            for column in ("user_segment", "order_status"):
                if column in row:
                    row[column] = row[column].strip().title()
            yield tuple(
                None if column in NULLABLE and not row[column].strip() else row[column]
                for column in columns
            )


def load(sources, dsn):
    counts = {}
    with psycopg.connect(dsn) as conn, conn.cursor() as cursor:
        for table, rows in sources.items():
            print(f"Cargando {table}...", flush=True)
            statement = sql.SQL("COPY {} ({}) FROM STDIN").format(
                sql.Identifier("public", table),
                sql.SQL(", ").join(map(sql.Identifier, COLUMNS[table])),
            )
            with cursor.copy(statement) as copy:
                for row in rows:
                    copy.write_row(row)
            counts[table] = cursor.rowcount
    return counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mock", action="store_true", help="Genera datos sintéticos")
    parser.add_argument("--seed", type=int, default=42, help="Semilla del modo sintético")
    parser.add_argument("--raw-dir", type=Path, default=RAW_DIR, help="Carpeta de archivos CSV")
    args = parser.parse_args()

    if args.mock:
        sources = mock_rows(args.seed)
    else:
        sources = {
            table: csv_rows(path, columns)
            for table, columns in COLUMNS.items()
            if (path := args.raw_dir / f"{table}.csv").is_file()
        }
        if not sources:
            parser.error(f"No se encontraron CSV compatibles en {args.raw_dir}. Usa --mock para generar datos.")

    dsn = os.environ.get("DATABASE_URL") or psycopg.conninfo.make_conninfo(
        host=os.environ.get("PGHOST", "127.0.0.1"),
        port=os.environ.get("PGPORT", os.environ.get("POSTGRES_PORT", "5432")),
        dbname=os.environ.get("PGDATABASE", "portfolio"),
        user=os.environ.get("PGUSER", "portfolio"),
        password=os.environ.get("PGPASSWORD", os.environ.get("POSTGRES_PASSWORD", "portfolio_local")),
        connect_timeout=5,
    )
    try:
        counts = load(sources, dsn)
    except (psycopg.Error, OSError, ValueError, csv.Error) as exc:
        parser.exit(1, f"Error de carga. Se revirtió la transacción: {exc}\n")

    print("Filas cargadas y confirmadas:")
    for table, count in counts.items():
        print(f"{table}: {count:,}")


if __name__ == "__main__":
    main()
