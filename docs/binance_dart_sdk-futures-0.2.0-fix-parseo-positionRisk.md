# Fix: `FuturesPosition` no coincidía con `GET /fapi/v2/positionRisk`

**Paquete:** `ash_binance_api_futures` · **Versión:** `0.1.0+1 → 0.2.0` (**breaking**) · **Fecha:** 2026-07-11
**Origen:** crash en MoonCry — `type 'Null' is not a subtype of type 'String' in type cast`, `futures_position.dart:38:58`.
**Incluye** el audit de los demás modelos tipados de los `USER_DATA` de Futuros (ver §Audit).

Validado con Dart 3.12.2. El fallo se **reprodujo de forma exacta** (mismo archivo, línea y columna) y se verificó corregido.

## Causa raíz

El fix de firma del core hizo que los Futuros por fin respondieran; el parser nunca se había ejecutado contra datos reales, y ahí saltó el siguiente defecto.

`FuturesPosition` estaba modelado según el arreglo `positions` de `GET /fapi/v2/account`, pero **solo** se construye desde `GET /fapi/v2/positionRisk`, que reporta otro conjunto de campos. Contra la respuesta real:

- `initialMargin`, `maintMargin`, `positionInitialMargin` y `openOrderInitialMargin` **no existen** en `positionRisk` → el `as String` sobre `null` reventaba en el primero (`initialMargin`, línea 38).
- El beneficio no realizado se llama **`unRealizedProfit`** (R mayúscula) en `positionRisk`; el modelo leía `unrealizedProfit` → habría sido el siguiente crash.
- `positionRisk` no manda el flag `isolated`; describe la aislación con `marginType`.
- `marginType` llega como `"isolated"`/`"cross"` (minúsculas), no como los `"ISOLATED"`/`"CROSSED"` del enum.

**Por qué la suite no lo detectó:** el fixture del test era una **unión sintética** de las dos formas de respuesta — traía a la vez los campos de `account` y los de `positionRisk`. Ningún endpoint real de Binance devuelve ese objeto. El fixture se escribió para satisfacer al modelo, en vez de escribirse el modelo contra el API.

## Cambios

**1. `models/futures_position.dart` — el modelo ahora sigue el contrato de V2.**
Los cuatro campos de margen que `positionRisk` no reporta pasan a `Decimal?`; `null` significa "este endpoint no lo reporta" y es deliberadamente distinto de un cero reportado. Se lee `unRealizedProfit` con respaldo a `unrealizedProfit`; `isolated` se deriva de `marginType` cuando falta; `marginType` acepta ambas grafías. Un campo requerido ausente ahora lanza `FormatException` **nombrando el campo**, en vez de un error de cast opaco (y reporta solo las claves del payload, nunca los valores: llevan saldos).

**2. `models/futures_position.dart` — campos que V2 sí manda y se descartaban.** Se exponen `breakEvenPrice` e `isAutoAddMargin`. `adlQuantile` además acepta la clave `adl` de V3.

**3. `rest/account.dart` — los errores de parseo se quedan dentro del `Result`.** `getPositionRisk` declara `Result<..., BinanceError>`, pero la excepción de `fromJson` se escapaba del `Result` y llegaba a la app como *unhandled exception* — exactamente lo que viste. Ahora devuelve `Result.failure(BinanceParseError(...))`. Mismo blindaje aplicado a `getIncomeHistory`, que tenía el mismo patrón.

**4. `pubspec.yaml` — `ash_binance_api_core: ^0.1.1+3` → `^0.1.2+1`.** Los `USER_DATA` de Futuros solo funcionan con el core que los firma; el constraint anterior admitía resolver a un core sin el fix (rechazo `-1102`). Ahora la dependencia real queda expresada.

## Por qué 0.2.0 (breaking)

Volver nullables esos cuatro campos rompe a quien los lea como no-nulos. En una `0.x`, `^0.1.0` resuelve `>=0.1.0 <0.2.0`, así que `0.2.0` **no** llega por resolución automática: nadie se rompe en silencio.

La alternativa no-breaking era rellenar con `Decimal.zero`, y se descartó: mostrar "margen inicial: 0" en una posición apalancada real es inventar dato, justo lo peor para una app de monitoreo. En la práctica nadie podía depender de esos valores — la llamada fallaba con `-1102` o crasheaba al parsear.

## Verificación

| Comprobación | Resultado |
|---|---|
| Repro del crash (payload real, árbol original) | `Null is not a subtype of String`, `futures_position.dart 38:58` — idéntico al de producción |
| Mismo payload con el modelo corregido | parsea OK |
| `dart analyze` (4 paquetes + ejemplos) | `No issues found!` |
| `dart test` futures | 69 passed (antes 61) |
| `dart test` core / spot / margin | 93 / 13 / 11 passed |
| `dart doc --dry-run` (futures) | OK |
| `scripts/check_integrity.py` | `[OK] Integridad verificada` |
| `melos publish --no-published` (dry-run) | solo `futures`, SUCCESS |

**Fixtures reemplazados por los payloads textuales de la documentación de Binance** (modo one-way y hedge), que es lo que habría atrapado el bug. Tests nuevos: parseo one-way y hedge; regresión sin `initialMargin`; payload estilo `account` (grafía `unrealizedProfit` + `isolated`); `FormatException` que nombra el campo faltante; `getPositionRisk` con payload real; y `getPositionRisk` devolviendo `Result.failure` en vez de lanzar.

## Audit de los demás modelos (raíz del mismo problema)

Los `USER_DATA` de Futuros nunca se habían ejecutado contra datos reales (todos morían con `-1102`). `positionRisk` fue el primero en llegar; audité los otros modelos tipados contra la documentación oficial, verificando cada uno con su payload textual.

| Ruta | Modelo | Estado |
|---|---|---|
| `GET /fapi/v1/order` · `openOrders` · `allOrders` | `FuturesOrder` | ✅ Correcto (sí traen `time`) |
| `GET /fapi/v1/income` | `Income` | ✅ Correcto (incluye `symbol: ""` y `tranId` numérico) |
| `POST /fapi/v1/order` (`newOrder`) | `FuturesOrder` | ❌ **Crasheaba** — corregido |
| `DELETE /fapi/v1/order` (`cancelOrder`) | `FuturesOrder` | ❌ **Crasheaba** — corregido |
| Resto de `USER_DATA` de Futuros | — | Devuelven `Map`/`List` crudos: no pueden crashear |

**Buena noticia para MoonCry:** las rutas de lectura que el fix de firma acaba de habilitar (`getOrder`, `getOpenOrders`, `getAllOrders`, `getIncomeHistory`) están limpias. No hay más crashes esperándote por ese lado.

**Hallazgo aparte, ajeno a tu reporte:** `newOrder()` y `cancelOrder()` crasheaban en **toda llamada exitosa**. Las respuestas de `POST` y `DELETE /fapi/v1/order` no traen `time` (solo `updateTime`), y el modelo lo exigía → `type 'Null' is not a subtype of type 'int' in type cast` (`order.dart:52`). Reproducido con los payloads de la doc. Es un bug **preexistente**: esas rutas van como `signed` y siempre fueron alcanzables, así que la ruta de escritura del SDK nunca funcionó. MoonCry es de solo lectura y no lo toca, pero cualquier consumidor que opere sí.

`FuturesOrder.time` pasa a `DateTime?` (los endpoints de consulta sí lo reportan; los de escritura no). Como `0.2.0` aún no está publicada, entra en el mismo release y evita un segundo bump breaking. De paso, `positionSide` usaba `firstWhere` **sin `orElse`**: lanzaba `StateError` ante cualquier valor fuera del enum; ahora cae a `PositionSide.both`, como el resto del paquete.

## Sobre V3 (`/fapi/v3/positionRisk`): no es drop-in

V3 sí reporta el desglose de margen, pero **no manda `leverage` ni `marginType`, ni `maxNotionalValue`** — migrar rompería esos tres campos. El SDK se queda en V2, que sigue documentado y vivo. Si más adelante interesa V3, corresponde un método aparte, no un cambio de ruta.

## Cómo aplicar y publicar

```sh
unzip -o binance_dart_sdk-futures-0.2.0-fix-parseo-positionRisk.zip -d /ruta/al/repo
melos bootstrap && melos run analyze && melos run test
melos publish --no-dry-run --no-published --yes   # publica solo futures 0.2.0
```

Antes de publicar, deja el árbol limpio (`git status`) para evitar el aviso de *"checked-in files are modified"* que salió la vez pasada. Y no uses `pkg:release:*`: haría un build-bump (`0.2.0+1`) y duplicaría el changelog.

## Después, en MoonCry

Subir el constraint de `ash_binance_api_futures` a `^0.2.0`. Si la app lee `initialMargin`, `maintMargin`, `positionInitialMargin` u `openOrderInitialMargin`, ahora son nullables: mostrar "—" cuando vengan en `null` (`/fapi/v2/positionRisk` no los reporta). Si necesitas esos valores, hay que tomarlos de `/fapi/v2/account`. Además, `getPositionRisk` ya no lanza: un payload ilegible llega como `Result.failure(BinanceParseError)` y conviene manejarlo.

## Observaciones (no bloqueantes, no tocadas)

- El `symbol` de `/fapi/v1/income` viene como `""` en los movimientos sin símbolo (p. ej. `TRANSFER`), y el modelo produce un `Symbol('')`. No crashea y queda cubierto por test, pero un `Symbol` vacío es semánticamente raro; si MoonCry lista movimientos, conviene tratarlo.
- La deriva de `dart format` sigue siendo preexistente (estilo "short" del repo vs "tall" del toolchain): `account.dart` y `binance_futures_test.dart` ya fallaban `format` en el zip original, antes de tocarlos. El archivo nuevo `futures_position.dart` sí queda `format`-limpio.
