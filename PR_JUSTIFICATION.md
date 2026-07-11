# Justificación de Cambio en Dependencias / CI

## Motivo del Cambio
Corrección de comportamiento en `ash_binance_api_core`: los endpoints `USER_DATA` de
Binance son *SIGNED* (HMAC/RSA/Ed25519 sobre el query canónico + `timestamp`
obligatorio), pero el transporte solo firmaba `SignedSecurityType`. Como
`UserDataSecurityType` es hermana —no hija— de `SignedSecurityType` en la jerarquía
`sealed`, todas las llamadas `USER_DATA` (usadas hoy únicamente por el paquete
`futures`) salían sin firmar y Binance las rechazaba con `-1102`. El fix vive por
completo en `core`, por lo que basta una publicación.

Este cambio toca la línea `version:` de un `pubspec.yaml` marcado `PROTECTED`, de ahí
esta justificación.

## Impacto
- **Versión:** `ash_binance_api_core` `0.1.1+3` → `0.1.2` (patch, no *breaking*:
  ningún consumidor podía usar `userData` con éxito y el contrato del listenKey no
  cambia).
- **Cascada por resolución normal:** `spot`, `margin` y `futures` dependen de
  `ash_binance_api_core: ^0.1.1+3`, constraint que ya admite `0.1.2`; toman la
  corrección sin necesidad de republicarse ni de tocar sus `pubspec.yaml`.
- **CI/workflows:** sin cambios en `.github/workflows/`.
- **Sin cambios de dependencias:** no se agregan, quitan ni re-fijan paquetes; el
  árbol de resolución del workspace permanece igual.

## Pruebas Realizadas
- `dart analyze` limpio en los cuatro paquetes (`core`, `spot`, `margin`, `futures`):
  `No issues found!`.
- `dart test` verde: `core` 93, `futures` 61, `spot` 13, `margin` 11.
- Tests nuevos en `core`: `userData` firmado (timestamp+signature), `userStream` sin
  firma (solo `X-MBX-APIKEY`), `public` sin firma; y el ciclo del listenKey del
  `FuturesUserDataFeed` como `userStream` con verbos `POST`/`PUT`/`DELETE`.
- `python3 scripts/check_integrity.py`: `[OK]`.
