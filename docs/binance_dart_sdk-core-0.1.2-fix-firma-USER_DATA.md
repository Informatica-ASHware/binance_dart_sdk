# Fix: firmar `USER_DATA`, reclasificar el listenKey como `USER_STREAM` y desbloquear el release

**Paquete:** `ash_binance_api_core` · **Publicado:** `0.1.2+1` (desde `0.1.1+3`) · **Fecha:** 2026-07-11
**Estado:** ✅ Publicado en pub.dev. El paquete `0.1.2+1` contiene el fix (verificado sobre el archivo descargado). Consumidores con `^0.1.1+3` resuelven a `0.1.2+1`.
**Alcance:** el core, más un ajuste de la config `melos:` del `pubspec.yaml` raíz. `spot`/`margin`/`futures` **no se tocan** y toman la corrección por resolución normal.

Validado con Dart 3.12.2 y Melos 7.8.2.

## Cambios de código (core)

**1. `lib/src/http/client.dart` — firmar también `USER_DATA`.** La condición `request.securityType is SignedSecurityType` se reemplazó por un predicado `_requiresSignature(securityType)` resuelto con un `switch` **exhaustivo** sobre el `sealed BinanceSecurityType`. Devuelve `true` para `SignedSecurityType` y `UserDataSecurityType` (ambos SIGNED en Binance) y `false` para `public`/`marketData`/`userStream`. Al ser exhaustivo, cualquier tipo de seguridad nuevo **no compila** hasta clasificarse. El bloque de firma queda intacto; solo cambió su disparador.

**2. `lib/src/user_data.dart` — el listenKey es `USER_STREAM`.** Las tres peticiones del `FuturesUserDataFeed` (`_obtainListenKey`, keep-alive y `stop()`) pasaron de `userData` a `userStream` (solo `X-MBX-APIKEY`, sin firma). Además `stop()` cierra el listenKey con `DELETE` (antes `POST`, que en Binance crea/renueva y no cerraba nada; ver decisión del §4 abajo).

**3. `lib/src/http/security.dart` — docstring corregido.** `USER_DATA` sí requiere firma; se corrigió tanto la `static const userData` como la clase `UserDataSecurityType`.

## Decisión explícita sobre el §4 (stop con DELETE): **entra**

`stop()` usaba `POST` para "cerrar" el listenKey, pero en Binance el cierre es `DELETE`; así, la llave vivía hasta expirar (~60 min). Se incluye el cambio a `HttpMethod.delete` porque es el mismo bloque ya reclasificado a `userStream`, ningún test previo fijaba `POST` y el bump `0.1.2` cubre correcciones de comportamiento.

## Publicación: qué pasó y qué quedó publicado

Se publicó `ash_binance_api_core 0.1.2+1` en pub.dev con el fix. Dos apuntes sobre el proceso (ambos reproducidos con Melos 7.8.2):

1. **`melos version … patch` no hace un patch semántico.** Hace un incremento de *build* (`0.1.1+3 → 0.1.1+4`, y sobre `0.1.2` → `0.1.2+1`). Ese es el origen del historial `+1/+2/+3` del paquete. El intento inicial con `pkg:release:core:patch` escribió `0.1.2+1` en el pubspec (el bump precede a la generación del changelog) y luego crasheaba; al publicar después, se subió `0.1.2+1`. Es equivalente a `0.1.2` (build metadata) y supera a `0.1.1+3`, así que **el fix llega igual** a los consumidores. `0.1.2+1` además encaja con el esquema `+N` propio del repo.

2. **El crash del changelog (ya resuelto).** La config `melos:` del pubspec raíz tenía `includeCommitId: true` sin `repository:`; Melos hacía `repository!.commitUrl(...)` sobre null (`changelog.dart:181`). **Fix incluido:** se agregó `repository:` a la config `melos:`. Con eso `melos version` termina `Versioning successful`.

**Limpieza recomendada del repo (no urgente; el fix ya está vivo):**

```sh
# Confirmar el estado que se publicó y dejar git limpio:
git add -A
git commit -m "chore(release): ash_binance_api_core 0.1.2+1"
git tag ash_binance_api_core-v0.1.2+1
git push --follow-tags
```

No republicar: pub.dev no permite re-subir `0.1.2+1`, y un `0.1.2` sería una versión menor e inútil. Para futuros patches limpios, fijar la versión a mano + `melos publish` (evitar `pkg:release:*`, que hace build-bumps).

> El paquete publicado trae `CHANGELOG` con encabezado `## 0.1.2` (era lo que había al publicar); localmente ya se reconcilió a `## 0.1.2+1`. Es cosmético y no afecta el consumo.

## Verificación

| Comprobación | Resultado |
|---|---|
| `dart analyze` (core, spot, margin, futures) | `No issues found!` |
| `dart test` core | 93 passed |
| `dart test` futures / spot / margin | 61 / 13 / 11 passed |
| `dart doc --dry-run` (core) | 0 warnings, 0 errors |
| `scripts/check_integrity.py` | `[OK] Integridad verificada` |
| `melos version` con `repository:` | `Versioning successful` (sin crash) |
| `melos publish --no-published` (dry-run) | `core`, 0 warnings, SUCCESS |
| Paquete publicado en pub.dev (`0.1.2+1`) | contiene el fix (verificado sobre el archivo) |

**Tests nuevos.** `client_test.dart`: `userData` con `timestamp`+`signature`; `userStream` con `X-MBX-APIKEY` y **sin** firma; `public` sin firma. `user_data_test.dart`: el ciclo del listenKey emite `userStream` con verbos `POST`/`PUT`/`DELETE`.

## Criterios de aceptación

- [x] `userData` sale firmado (unit con timestamp+signature).
- [x] listenKey como `userStream` sin firma (unit).
- [x] Docstring de `UserDataSecurityType` corregido.
- [x] Suite del core en verde; analyze limpio; integridad OK.
- [x] `CHANGELOG` + versión `0.1.2` con su `PR_JUSTIFICATION.md`.
- [x] Decisión explícita sobre el §4: **entra** (stop con DELETE).
- [x] Vía de publicación desbloqueada (config `melos:` + `melos publish`).
- [ ] (Opcional) humo real 4/4 con `binance_key_check` — requiere llave HMAC.
- [x] `ash_binance_api_core` publicado en pub.dev (**`0.1.2+1`**).

## Nota sobre `dart format` (deriva preexistente, ajena a este fix)

El repo usa el estilo "short" antiguo; bajo Dart 3.12 (estilo "tall") los archivos originales del zip ya fallan `dart format --set-exit-if-changed` sin cambios míos. Por eso **no** se corrió un `format` repo-wide. Las adiciones de este fix sí son format-estables (el `switch` va con un `arm` por línea, idéntico en short y tall). Normalizar el formato conviene en un commit aparte con el toolchain de CI (`Flutter 3.41.7`).

## Cómo aplicar

Este `.zip` es un *overlay* del repo (solo archivos creados/modificados en sus rutas reales). Extráelo sobre la raíz del repo:

```sh
unzip -o binance_dart_sdk-core-0.1.2-fix-firma-USER_DATA.zip -d /ruta/al/repo
```

## Después, en MoonCry (fuera de este encargo)

Con el core `0.1.2+1` publicado: en `mobile/pubspec.yaml` el constraint `^0.1.1+3` ya resuelve a `0.1.2+1` (basta `dart pub upgrade ash_binance_api_core`; opcional subirlo a `^0.1.2+1`). Luego retirar `mobile/lib/services/binance_signing_client.dart`, su test y el wiring en `binance_repository.dart`. Anotado en `docs/MoonCry-Binance-Plan.md` §10.

## Observaciones menores (no bloqueantes)

- El CI activa `melos` sin fijar versión (`dart pub global activate melos` → hoy 8.x), mientras el pubspec fija `^7.0.0`. Conviene alinear.
- `CLAUDE.md`/`.cursorrules` referencian una carpeta `directivas/` que no existe en el árbol entregado.
- El `CHANGELOG` de `0.1.1` menciona `pointycastle 4.0.0`, pero el `pubspec` fija `^3.9.1`. Inconsistencia previa, ajena a este fix.
