# Justificación de Cambio en Dependencias / CI

## Motivo del Cambio

Dos cambios sobre archivos `PROTECTED`, ambos parte del mismo fix del core:

1. **`packages/ash_binance_api_core/pubspec.yaml` — versión `0.1.2+1` (desde `0.1.1+3`).**
   Los endpoints `USER_DATA` de Binance son *SIGNED* (HMAC/RSA/Ed25519 sobre el
   query canónico + `timestamp`), pero el transporte solo firmaba
   `SignedSecurityType`. Como `UserDataSecurityType` es hermana —no hija— de
   `SignedSecurityType` en la jerarquía `sealed`, las llamadas `USER_DATA` (hoy
   solo en `futures`) salían sin firmar y Binance las rechazaba con `-1102`. El
   fix vive por completo en `core`. (La versión se fijó como `0.1.2`; la
   publicación quedó como `0.1.2+1` — ver nota de publicación.)

2. **`pubspec.yaml` (raíz) — agregar `repository:` a la config `melos:`.**
   La config declara `command.version.includeCommitId: true` pero no definía
   `repository:`. Al generar el changelog de una versión con commits, Melos
   ejecuta `repository!.commitUrl(commit.id)`; con `repository` en null aborta con
   `Null check operator used on a null value` (`changelog.dart:181`), rompiendo
   `melos version` y los scripts `pkg:release:*`. Se agrega la URL real del repo.

## Impacto

- **Versión publicada:** `ash_binance_api_core` `0.1.2+1` (patch + build, no
  *breaking*). Consistente con el esquema `+N` ya presente en el historial del
  paquete (`0.1.1+1/+2/+3`).
- **Cascada por resolución normal:** `spot`, `margin` y `futures` dependen de
  `ash_binance_api_core: ^0.1.1+3`, constraint que admite `0.1.2+1`; toman la
  corrección sin republicarse.
- **Config `melos:`:** `repository:` solo afecta generación de changelog/enlaces.
  No cambia resolución, build ni número de versión.
- **Sin cambios de dependencias.**

## Nota de publicación

`melos version <pkg> patch` en este monorepo hace incrementos de *build*
(`0.1.1+3 → 0.1.1+4`; sobre `0.1.2` → `0.1.2+1`), no un patch semántico. El intento
inicial con `pkg:release:core:patch` dejó el pubspec en `0.1.2+1` (el bump se
escribe antes de generar el changelog, que crasheaba). `melos publish` publicó ese
`0.1.2+1`. Es funcionalmente equivalente a `0.1.2` (build metadata) y supera a
`0.1.1+3`, así que consumidores en `^0.1.1+3` reciben el fix. No se republica.

## Pruebas Realizadas

- `dart analyze` limpio en los cuatro paquetes: `No issues found!`.
- `dart test` verde: `core` 93, `futures` 61, `spot` 13, `margin` 11.
- Con `repository:` agregado, `melos version` termina `Versioning successful`.
- Verificado sobre el paquete descargado de pub.dev (`0.1.2+1`): contiene
  `_requiresSignature`, 0 usos de `is SignedSecurityType`, 3 de `userStream`,
  `stop()` con `DELETE`, 0 `userData` sin firmar.
- `python3 scripts/check_integrity.py`: `[OK]`.
