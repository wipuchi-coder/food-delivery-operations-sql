# Notas de negocio

El modelo se inspira en Zomato / Dishcover Food Delivery. Cada pedido identifica a un usuario y un restaurante. Ambos se asocian a una ciudad.

- Los identificadores se proporcionan al cargar los datos. Los campos sujetos a un rango o lista de valores pueden quedar en NULL cuando la ficha no los exige como obligatorios.
- La calificación promedio publicada pertenece al restaurante. La calificación individual pertenece al pedido.
- El paso de carga determinará el mapeo de columnas de origen y las unidades monetarias.
