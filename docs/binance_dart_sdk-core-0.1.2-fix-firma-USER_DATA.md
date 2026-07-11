# Fix: firmar `USER_DATA` y reclasificar el listenKey como `USER_STREAM`

**Paquete:** `ash_binance_api_core` · **Versión:** `0.1.1+3 → 0.1.2` · **Fecha:** 2026-07-11
**Alcance:** solo el core. `spot`/`margin`/`futures` **no se tocan** y toman la corrección por resolución normal (`^0.1.1+3` ya admite `0.1.2`).

Validado con Dart 3.12.2 (stable): `dart analyze` sin warnings en los 4 paquetes, suite del core en verde y `dart doc --dry-run` 0/0.

## Cambios aplicados

**1. `lib/src/http/client.dart` — firmar también `USER_DATA`.** La condición `request.securityType is SignedSecurityType` se reemplazó por un predicado `_requiresSignature(securityType)` resuelto con un `switch` **exhaustivo** sobre el `sealed BinanceSecurityType`. Devuelve `true` para `SignedSecurityType` y `UserDataSecurityType` (ambos SIGNED en Binance) y `false` para `public`/`marketData`/`userStream`. Al ser exhaustivo, cualquier tipo de seguridad nuevo **no compila** hasta clasificarse: la "mina" que causó este bug no puede repetirse en silencio. El bloque de firma (timestamp + query canónico + signature) queda intacto; solo cambió su disparador.

**2. `lib/src/user_data.dart` — el listenKey es `USER_STREAM`.** Las tres peticiones del `FuturesUserDataFeed` (`_obtainListenKey`, keep-alive y `stop()`) pasaron de `BinanceSecurityType.userData` a `BinanceSecurityType.userStream` (solo `X-MBX-APIKEY`, sin firma). Sin esto, al volverse firmable `userData`, el listenKey saldría firmado —lo que Binance no espera.

**3. `lib/src/http/security.dart` — docstring corregido.** El comentario de `userData` decía "requires an API key but no signature", lo cual contradice al API: los endpoints `USER_DATA` son SIGNED. Se corrigió tanto la `static const userData` como la clase `UserDataSecurityType`.

## Decisión explícita sobre el §4 (stop con DELETE): **entra**

`FuturesUserDataFeed.stop()` cerraba el listenKey con `POST`, pero en Binance `POST` **crea/renueva**; el cierre real es `DELETE`. Tal cual estaba, `stop()` no cerraba nada y la llave vivía hasta expirar (~60 min). Se cambió a `HttpMethod.delete`.

Razones para incluirlo y no solo anotarlo: es exactamente el mismo bloque que ya se estaba reclasificando a `userStream`; dejarlo en `POST` sería incoherente; es un bug de corrección real; ningún test previo fijaba `POST`, así que no rompe contrato; y el bump `0.1.2` ya cubre correcciones de comportamiento.

## Verificación

| Comprobación | Resultado |
|---|---|
| `dart analyze` (core, spot, margin, futures) | `No issues found!` |
| `dart test` core | 93 passed |
| `dart test` futures / spot / margin | 61 / 13 / 11 passed |
| `dart doc --dry-run` (core) | 0 warnings, 0 errors |
| `scripts/check_integrity.py` | `[OK] Integridad verificada` |

**Tests nuevos.** En `test/http/client_test.dart`: `userData` sale con `timestamp`+`signature`; `userStream` sale con `X-MBX-APIKEY` y **sin** `timestamp`/`signature`; `public` sin firma; `signed` sigue cubierto por el test existente. En `test/user_data_test.dart`: el ciclo del listenKey emite requests `userStream` con verbos `POST` (obtener), `PUT` (keep-alive) y `DELETE` (cierre).

## Criterios de aceptación

- [x] `userData` sale firmado (unit con timestamp+signature en el query).
- [x] Las tres peticiones de listenKey van como `userStream` sin firma (unit).
- [x] Docstring de `UserDataSecurityType` corregido.
- [x] Suite del core en verde; analyze limpio; integridad OK.
- [x] `CHANGELOG` + versión `0.1.2` con su `PR_JUSTIFICATION.md`.
- [x] Decisión explícita sobre el §4: **entra** (stop con DELETE).
- [ ] (Opcional) humo real 4/4 con `binance_key_check` — requiere llave HMAC; no ejecutable aquí.
- [ ] `ash_binance_api_core` 0.1.2 publicado en pub.dev — paso manual del maintainer.

## Nota sobre `dart format` (deriva preexistente, ajena a este fix)

El repo está formateado con el estilo "short" antiguo. Bajo Dart 3.12 (estilo "tall", default desde 3.7) **los archivos originales del zip ya fallan** `dart format --set-exit-if-changed` sin ningún cambio mío: es una deriva preexistente. Por eso **no** se corrió un `format` repo-wide, que habría reformateado cientos de líneas ajenas y enterrado el fix.

Las adiciones de este parche sí son format-estables: el `switch` de `_requiresSignature` se escribió con un `arm` por línea (cada uno cabe en 80 columnas), de modo que produce salida **idéntica** bajo los estilos short y tall. `security.dart` y `client_test.dart` pasan `format --set-exit-if-changed` limpios.

Recomendación: normalizar el formato del repo en un commit aparte con el toolchain que fija CI (`Flutter 3.41.7`), sin mezclarlo con este fix.

## Cómo aplicar y publicar

Este `.zip` es un *overlay* del repo: contiene solo los archivos creados/modificados en sus rutas reales. Extráelo sobre la raíz del repo (reemplaza esos archivos por completo; equivale a aplicar el fix):

```sh
unzip -o binance_dart_sdk-core-0.1.2-fix-firma-USER_DATA.zip -d /ruta/al/repo
```

Luego, el flujo del repo:

```sh
melos bootstrap
melos run analyze && melos run test
# publicar solo el core (cascada a spot/margin/futures por resolución):
melos run pkg:release:core:patch
```

## Después, en MoonCry (fuera de este encargo)

Publicado el core 0.1.2: subir el constraint en `mobile/pubspec.yaml`, retirar `mobile/lib/services/binance_signing_client.dart`, su test y el wiring en `binance_repository.dart`. Ya quedó anotado en `docs/MoonCry-Binance-Plan.md` §10.

## Observaciones menores (no bloqueantes, no tocadas)

- `CLAUDE.md`/`.cursorrules` referencian una carpeta `directivas/` que no existe en el árbol entregado.
- El `CHANGELOG` de `0.1.1` menciona `pointycastle 4.0.0`, pero el `pubspec` fija `^3.9.1` (resuelve a 3.9.1). Inconsistencia previa, ajena a este fix.
