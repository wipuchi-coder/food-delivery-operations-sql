# Resumen ejecutivo de operaciones

Estas muestras se obtuvieron al ejecutar [las ocho consultas](../sql/04_business_queries.sql) en PostgreSQL 16 sobre 120.000 pedidos sintéticos de 2023 a 2026, generados con la semilla 42. Los importes están en unidades monetarias del modelo. En Q1, Q5 y Q6, los ingresos suman solo pedidos con estado `Delivered`. Los resultados sirven para demostrar el método y no representan operaciones reales de Zomato o Dishcover.

En esta simulación, **320 de los 500 restaurantes (64,00 %)** generaron al menos el 80 % de los ingresos. Los pedidos tardíos tuvieron una calificación media **0,50 puntos menor**, mientras que su tasa de recompra a 30 días fue **0,13 puntos porcentuales menor**.

## Q1. Crecimiento interanual en Mumbai

| Año | Ingresos | Pedidos completados | YoY ingresos | YoY pedidos |
| --- | ---: | ---: | ---: | ---: |
| 2023 | 647.868,87 | 1.013 | — | — |
| 2024 | 935.153,47 | 1.522 | 44,34 % | 50,25 % |
| 2025 | 1.401.742,76 | 2.244 | 49,89 % | 47,44 % |
| 2026 | 1.678.881,15 | 2.691 | 19,77 % | 19,92 % |

El crecimiento de ingresos en Mumbai se desaceleró en 2026. El año 2023 carece de base de comparación. Al usar CSV con años parciales, conviene comprobar que las ventanas comparadas tengan la misma cobertura.

## Q2. Tres primeros puestos de Mumbai

| Puesto | Restaurante | Completados | Ticket medio | Calificación media | Calificaciones |
| ---: | --- | ---: | ---: | ---: | ---: |
| 1 | Tandoor House 451 | 229 | 975,67 | 4,38 | 131 |
| 2 | Tandoor House 31 | 223 | 966,89 | 4,39 | 116 |
| 3 | Tandoor House 166 | 222 | 966,61 | 4,45 | 116 |

El ticket medio determina el orden principal y la calificación desempata. El puesto 3 recibió la mejor calificación de los tres.

## Q3. Precio y demanda observada

| Nivel | Restaurantes con pedidos | Pedidos | Pedidos por restaurante | Calificación | Entrega media (min) | Cancelación |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Budget | 106 | 28.220 | 266,23 | 4,28 | 36,70 | 5,02 % |
| Mid-Range | 180 | 47.932 | 266,29 | 4,28 | 36,83 | 4,90 % |
| Premium | 127 | 33.436 | 263,28 | 4,29 | 36,84 | 4,91 % |
| Luxury | 40 | 10.412 | 260,30 | 4,27 | 36,73 | 4,94 % |

Mid-Range concentra más pedidos y restaurantes. Su volumen por restaurante es casi idéntico al de Budget. Para estimar elasticidad harían falta datos sobre cambios de precio y un diseño que aísle su efecto.

## Q4. Nichos de cocina por región

| Región | Cocina en primer lugar | Restaurantes disponibles | Pedidos completados | Pedidos por restaurante |
| --- | --- | ---: | ---: | ---: |
| Delhi | Street Food | 8 | 1.670 | 208,75 |
| Gujarat | Chinese | 7 | 1.697 | 242,43 |
| Karnataka | Fast Food | 14 | 3.405 | 243,21 |
| Maharashtra | Bakery | 20 | 4.713 | 235,65 |

Fast Food lidera en Karnataka y es un candidato para investigar capacidad y demanda. El ratio mide uso de la oferta disponible. Para confirmar demanda insatisfecha harían falta señales como búsquedas sin resultados o pedidos rechazados. Un pedido puede contar en varias cocinas, por lo que las categorías no son aditivas.

## Q5. Subtotales de ciudad, región y plataforma

| Nivel | Región | Ciudad | Ingresos | % de plataforma | Pedidos | Cancelación |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| Ciudad | Maharashtra | Mumbai | 4.663.646,25 | 7,20 % | 8.480 | 4,69 % |
| Región | Maharashtra | — | 13.648.139,30 | 21,06 % | 24.647 | 4,78 % |
| Total general | — | — | 64.800.366,69 | 100,00 % | 120.000 | 4,93 % |

Maharashtra aporta el 21,06 % de los ingresos. Los subtotales ya incluyen las ciudades correspondientes.

## Q6. Umbral acumulado del 80 %

| Puesto | Restaurante | Ingresos | Ingresos acumulados |
| ---: | --- | ---: | ---: |
| 1 | Tandoor House 457 | 253.016,83 | 0,39 % |
| 319 | Masala Table 224 | 120.007,14 | 79,96 % |
| 320 | Urban Kitchen 347 | 119.832,75 | 80,14 % |

El umbral se cruza en el puesto 320, equivalente al 64,00 % del catálogo inscrito, incluidos restaurantes con ingresos cero.

## Q7. Cuartiles de frecuencia

| Cuartil | Usuarios recurrentes | Pedidos completados medios | Días medios entre pedidos |
| ---: | ---: | ---: | ---: |
| 1 | 2.499 | 14,85 | 70,40 |
| 2 | 2.499 | 11,48 | 89,54 |
| 3 | 2.499 | 9,35 | 106,54 |
| 4 | 2.499 | 6,58 | 161,54 |

Los 9.996 usuarios recurrentes se repartieron en cuatro grupos iguales. El cuartil 1 vuelve a comprar en promedio con 91,14 días menos de espera que el cuartil 4. El ranking usa el total observado de pedidos completados, por lo que la antigüedad del usuario puede influir en su cuartil.

## Q8. Puntualidad y recompra a 30 días

| Entrega | Pedidos con seguimiento completo | Calificaciones | Calificación media | Recompras | Tasa de recompra |
| --- | ---: | ---: | ---: | ---: | ---: |
| A tiempo | 89.520 | 47.644 | 4,38 | 25.796 | 28,82 % |
| Tardía | 21.018 | 11.223 | 3,88 | 6.031 | 28,69 % |

La cohorte incluye entregas con duración registrada y 30 días observables después del pedido. Una recompra es el siguiente pedido no cancelado del usuario dentro de esa ventana. La calificación media usa pedidos calificados y la tasa usa todos los pedidos elegibles. Las diferencias son descriptivas.

## Controles ejecutados

- Q1, Q5 y Q6 conciliaron ingresos de **64.800.366,69**. Los subtotales regionales sumaron ese mismo importe.
- Los niveles de precio de Q3 sumaron los **120.000** pedidos de Q5. Los resultados de Q2 cumplieron el mínimo de 30 pedidos y los primeros tres puestos.
- En Q6 se comprobó con importes sin redondear que los primeros 319 restaurantes quedaron por debajo del 80 % y el número 320 superó el umbral.
- Q7 devolvió cuatro grupos iguales. En Q8, las recompras de cada cohorte quedaron dentro de sus respectivos denominadores.
