# Justificación de Cambio en Dependencias / CI

Cambios sobre `packages/ash_binance_api_futures/pubspec.yaml` (marcado `PROTECTED`)
y sobre los `pubspec.yaml` de dos paquetes de ejemplo.

## Motivo del Cambio

1. **Versión `0.1.0+1` → `0.2.0` (cambio breaking).**
   `FuturesPosition` estaba modelado según el arreglo `positions` de
   `GET /fapi/v2/account`, pero solo se construye desde `GET /fapi/v2/positionRisk`,
   que reporta otro conjunto de campos. Con una respuesta real, el parseo lanzaba
   `type 'Null' is not a subtype of type 'String' in type cast`
   (`futures_position.dart:38`), reproducido de forma exacta con el payload de la
   documentación oficial. Corregirlo obliga a que `initialMargin`, `maintMargin`,
   `positionInitialMargin` y `openOrderInitialMargin` pasen a `Decimal?`, porque
   ese endpoint **no los reporta**; devolver cero sería inventar dato en una app de
   monitoreo. Al ser un cambio breaking en una `0.x`, corresponde subir el minor:
   `^0.1.0` resuelve `>=0.1.0 <0.2.0`, de modo que `0.2.0` no llega por resolución
   automática y ningún consumidor se rompe en silencio.

   La misma versión recoge un segundo hallazgo del audit posterior: `FuturesOrder.time`
   pasa a `DateTime?` porque las respuestas de `POST` y `DELETE /fapi/v1/order` no lo
   reportan, y `newOrder()`/`cancelOrder()` crasheaban en toda llamada exitosa
   (`order.dart:52`, reproducido con los payloads de la doc). Al no estar `0.2.0`
   publicada todavía, entra en el mismo release y evita un segundo bump breaking.

2. **`ash_binance_api_core: ^0.1.1+3` → `^0.1.2+1`.**
   Los endpoints `USER_DATA` de Futuros solo funcionan con el core que los firma
   (fix publicado en `0.1.2+1`). El constraint anterior admitía resolver a un core
   que los enviaba sin firma, y Binance los rechazaba con `-1102`. Subirlo deja la
   dependencia real expresada en el pubspec en vez de quedar como supuesto.

3. **`ash_binance_api_futures: ^0.1.0+1` → `^0.2.0` en dos ejemplos**
   (`packages/ash_binance_api_futures/example/pubspec.yaml` y
   `examples/futures_position_monitor/pubspec.yaml`). Sin esto el workspace no
   resuelve (`version solving failed`). Ambos son `publish_to: none` y solo leen
   `unrealizedProfit`, que sigue siendo no-nullable: no requieren cambios de código.

## Impacto

- **Versión publicable:** `ash_binance_api_futures` `0.2.0` (breaking).
- **Consumidores:** deben subir el constraint a `^0.2.0` y tratar como nullable los
  cuatro campos de margen. Nadie podía usarlos antes: la llamada fallaba con `-1102`
  (core sin firma) o crasheaba al parsear, así que no hay uso exitoso que romper.
- **Resolución:** `core` no se republica; `0.1.2+1` ya está en pub.dev.
  `spot`/`margin` no dependen de `futures` y no se ven afectados.
- **CI/workflows:** sin cambios.
- **Dependencias nuevas:** ninguna; solo se eleva el constraint del core.

## Pruebas Realizadas

- **Reproducción del fallo:** con el árbol original y el payload documentado de
  `/fapi/v2/positionRisk`, el test falla con el error exacto reportado en producción
  (`futures_position.dart 38:58`); con el modelo corregido, parsea correctamente.
- `dart analyze` limpio en los cuatro paquetes: `No issues found!`.
- `dart test`: `futures` 65 (antes 61), `core` 93, `spot` 13, `margin` 11.
- Fixtures de test reemplazados por los payloads **textuales** de la documentación
  de Binance (modo one-way y hedge); el fixture anterior era una unión sintética de
  dos endpoints distintos y por eso el bug pasó la suite.
- `python3 scripts/check_integrity.py`: `[OK]`.
