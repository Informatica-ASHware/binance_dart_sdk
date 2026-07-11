# Justificación de Cambio en Dependencias / CI

## Motivo del Cambio

Dos cambios sobre archivos `PROTECTED`, ambos parte del mismo fix del core:

1. **`packages/ash_binance_api_core/pubspec.yaml` — bump `0.1.1+3` → `0.1.2`.**
   Los endpoints `USER_DATA` de Binance son *SIGNED* (HMAC/RSA/Ed25519 sobre el
   query canónico + `timestamp`), pero el transporte solo firmaba
   `SignedSecurityType`. Como `UserDataSecurityType` es hermana —no hija— de
   `SignedSecurityType` en la jerarquía `sealed`, las llamadas `USER_DATA` (hoy
   solo en `futures`) salían sin firmar y Binance las rechazaba con `-1102`. El
   fix vive por completo en `core`.

2. **`pubspec.yaml` (raíz) — agregar `repository:` a la config `melos:`.**
   La config declara `command.version.includeCommitId: true` pero no define
   `repository:`. Al generar el changelog de una versión con commits, Melos
   ejecuta `repository!.commitUrl(commit.id)`; con `repository` en null aborta con
   `Null check operator used on a null value` (`changelog.dart:181`). Esto rompe
   `melos version` y, por tanto, los scripts `pkg:release:*`. Se agrega la URL
   real del repositorio para que la generación del changelog funcione.

## Impacto

- **Versión:** `ash_binance_api_core` `0.1.1+3` → `0.1.2` (patch, no *breaking*:
  ningún consumidor podía usar `userData` con éxito y el contrato del listenKey no
  cambia).
- **Cascada por resolución normal:** `spot`, `margin` y `futures` dependen de
  `ash_binance_api_core: ^0.1.1+3`, constraint que ya admite `0.1.2`; toman la
  corrección sin republicarse ni tocar sus `pubspec.yaml`.
- **Config `melos:`:** `repository:` solo afecta la generación de changelog/enlaces
  (issues y commits). No cambia resolución, build ni el número de versión.
- **Sin cambios de dependencias:** no se agregan, quitan ni re-fijan paquetes.

## Nota de publicación (comportamiento de `melos version`)

`melos version <pkg> patch` en este monorepo hace un incremento de *build*
(`0.1.1+3 → 0.1.1+4`; de ahí el historial `+1/+2/+3`), **no** un patch semántico a
`0.1.2`. Por eso el `0.1.2` de este fix se fija manualmente y la publicación se hace
saltándose `melos version`:

```sh
melos publish --no-dry-run --no-published --yes   # publica solo core 0.1.2
```

El `repository:` agregado desbloquea `melos version`/`pkg:release:*` para usos
futuros, pero para bumps de patch limpios conviene seguir fijando la versión a mano.

## Pruebas Realizadas

- `dart analyze` limpio en los cuatro paquetes: `No issues found!`.
- `dart test` verde: `core` 93, `futures` 61, `spot` 13, `margin` 11.
- `melos version` reproducía el crash (`changelog.dart:181`); con `repository:`
  agregado, `melos version` termina con `Versioning successful`.
- `melos publish --no-published` (dry-run) valida `core` 0.1.2 con **0 warnings**.
- `python3 scripts/check_integrity.py`: `[OK]`.
