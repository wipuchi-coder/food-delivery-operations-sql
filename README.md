> 🌐 **Idioma / Language:** [🇪🇸 Español](README.md) | [🇺🇸 English](README.en.md)

# Análisis de operaciones de reparto de comida y restaurantes

Un proyecto de portafolio en PostgreSQL 16 que convierte los pedidos de la plataforma en un modelo BI para rastrear el crecimiento por ciudad, el desempeño de los restaurantes, el oferta gastronómica y las compras repetidas. El caso de estudio está inspirado en Zomato / Dishcover Food Delivery. La demostración reproducible utiliza pedidos sintéticos generadas con la semilla 42 y cubre el período 2023–2026.

## Problema empresarial y arquitectura

Los operadores del mercado necesitan saber dónde está creciendo la demanda, dónde puede verse afectada la oferta de los restaurantes y cómo se relaciona el desempeño de la entrega con la experiencia del cliente. La canalización carga archivos CSV o registros sintéticos en tablas relacionales validadas, los estandariza en la capa de preparación y publica un esquema en estrella con una fila de hechos por pedido.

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

El diagrama muestra claves lógicas para las relaciones BI. La capa de análisis utiliza vistas, mientras que PostgreSQL impone la integridad en las tablas subyacentes. La ciudad del pedido es la ciudad del restaurante. Las fechas del calendario utilizan UTC.

## Aspectos destacados de la ingeniería de datos

- **Ingestión transaccional.** Un cargador Python utiliza psycopg COPY en orden de dependencia. Una infracción de restricción revierte toda la carga. La demostración inicial genera 15 ciudades, 500 restaurantes, 10,000 usuarios y 120,000 pedidos.
- **Normalización de la cocina.** La fuente conserva su campo de cocina separado por comas. `stg_restaurant_cuisines` lo divide, recorta, coloca títulos y deduplica en una fila por restaurante y cocina. La dimensión del restaurante permanece en una fila por restaurante y conserva la primera cocina limpia en el orden de origen.
- **Conciliación exacta.** La capa de preparación, la vista de hechos y el hecho unido a la izquierda a las cuatro dimensiones arrojaron **120,000 pedidos** y **73,686,754.53** en importe bruto del pedido. No se duplicaron pedidos ni les faltó ninguna dimensión. Los pedidos marcados como `Delivered` representan **64,800,366.69**. Los importes utilizan las unidades monetarias de la demostración.
- **Definiciones de métricas explícitas.** Los ingresos utilizan pedidos `Delivered`. La tasa de cancelación utiliza todos los pedidos. Una entrega tardía tiene una duración medida superior a 45 minutos; las comparaciones de tiempo excluyen filas sin una medición.

## Hallazgos de negocio

|Observación|Resultado de los datos sintéticos|
| --- | --- |
| Concentración de ingresos | **320 de 500 restaurantes (64.00%)** generaron **80.14%** de los ingresos de pedidos completados. |
|Experiencia de entrega|La calificación promedio cayó de **4.38** para entregas a tiempo a **3.88** para entregas tardías.|
| Recompra | La tasa a 30 días fue **28.82%** tras las entregas puntuales y **28.69%** tras las tardías, entre los pedidos con una ventana de observación completa. |
|Concentración regional|Maharashtra contribuyó con el **21.06%** de los ingresos por pedidos completados.|
| Demanda por tipo de cocina | La comida rápida encabezó la demanda en Karnataka con **243.21 pedidos completados por restaurante disponible**. |

Estos son hallazgos descriptivos de una simulación. El [resumen ejecutivo](docs/insights_summary.md) proporciona resultados de consulta reales para los ocho análisis, sus denominadores y sus limitaciones.

## Ajuste de rendimiento SQL (EXPLAIN ANALYZE)

La evaluación inicial midió las ocho consultas y seleccionó Q8, Q1 y Q7 según la mediana del tiempo de ejecución. Cada fase del benchmark incluyó una ejecución de calentamiento y tres mediciones en PostgreSQL 16.16. Los tipos de escaneo se refieren a `delivery_orders`.

| Consulta | Valor inicial | Consulta original + índices | Consulta reescrita + índices | Cambio frente al valor inicial |
| --- | --- | --- | --- | --- |
|Q1 · Crecimiento interanual| 415.749 ms · Seq Scan | 460.834 ms · Seq Scan | 94.224 ms · Seq Scan | −77.3% |
|Q7 · Frecuencia de compra| 355.024 ms · Seq Scan | 349.512 ms · Seq Scan | 94.134 ms · Index Only Scan | −73.5% |
|Q8 · Entrega tardía y repetición de compra| 468.576 ms · Seq Scan | 485.740 ms · Seq Scan | 117.979 ms · Seq Scan + Index Only Scan | −74.8% |

La consulta SQL original mantuvo los mismos planes después de la indexación. La reescritura de Q1 agrupa los pedidos directamente por año UTC y aún favorece los escaneos secuenciales. Las reescrituras Q7 y Q8 utilizan el índice de usuario/tiempo de cobertura para sus ventanas cronológicas y eliminan lecturas y escrituras temporales. Las lecturas de bloques compartidos fueron cero durante el benchmark de caché precalentada. El script de optimización registra aciertos en bloques compartidos, E/S temporales y el costo de llevar índices adicionales. Las comprobaciones bidireccionales de `EXCEPT ALL` confirmaron que las reescrituras arrojaron los mismos resultados que los originales en este conjunto de datos.

## Inicio rápido (3 comandos)

Desde la raíz del repositorio en macOS, Linux o WSL, con Docker Compose v2, Python 3, y una base de datos de proyecto nueva:

```sh
docker compose up -d --wait
sh scripts/bootstrap.sh
docker compose exec -T db psql -X -U portfolio -d portfolio -v ON_ERROR_STOP=1 -f - < sql/04_business_queries.sql
```

Bootstrap crea un entorno virtual local, instala psycopg, aplica el esquema, carga la demostración y crea las vistas de preparación y dimensionales. El volumen Docker conserva la base de datos entre ejecuciones. Ejecute el script de inicialización una vez por cada base de datos nueva. El servicio de Docker Compose se vincula a `127.0.0.1:5432` de forma predeterminada. Exporte `POSTGRES_PORT` y `POSTGRES_PASSWORD` en su shell si los anula para que tanto Compose como el cargador reciban los mismos valores.

Para ejecutar la evaluación comparativa de rendimiento y conciliación en la demostración cargada:

```sh
docker compose exec -T db psql -X -U portfolio -d portfolio -v ON_ERROR_STOP=1 -f - < sql/checks/03_dimensional_quality.sql
docker compose exec -T db psql -X -U portfolio -d portfolio -v ON_ERROR_STOP=1 -f - < sql/05_performance.sql
```

Para una carga CSV, aplique [el esquema base](sql/01_schema.sql) a una base de datos nueva, instale [la dependencia Python](requirements.txt) y ejecute `python scripts/load_data.py` sin `--mock`. Coloque `cities.csv`, `restaurants.csv`, `users.csv` y `delivery_orders.csv` en `data/raw/`. El cargador lee los archivos que encuentra en orden de dependencia con codificación UTF-8 separadores de coma y encabezados que coinciden con la tabla de destino. Escriba entre comillas los textos que contengan comas, deje vacíos los campos opcionales para SQL NULL y indique una zona horaria explícita para las marcas de tiempo de los pedidos. Después, aplique los scripts SQL de preparación y del modelo dimensional.

## Guía del repositorio

|Ruta|Propósito|
| --- | --- |
| [sql/01_schema.sql](sql/01_schema.sql) |Tablas relacionales, claves foráneas, restricciones y documentación de columnas|
| [sql/02_cleaning_views.sql](sql/02_cleaning_views.sql) | Vistas de preparación y tipos de cocina normalizados |
| [sql/03_dimensional_model.sql](sql/03_dimensional_model.sql) | Cuatro dimensiones y la vista de hechos de pedidos |
| [sql/04_business_queries.sql](sql/04_business_queries.sql) |Ocho análisis empresariales|
| [sql/05_performance.sql](sql/05_performance.sql) |Definiciones de índices, planes de referencia y alternativas optimizadas|
| [sql/checks/03_dimensional_quality.sql](sql/checks/03_dimensional_quality.sql) |Recuento de filas, cobertura dimensional y conciliación monetaria|
| [docs/erd.md](docs/erd.md) |Modelo relacional y claves de negocio.|
