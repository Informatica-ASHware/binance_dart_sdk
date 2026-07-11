## 0.1.2+1

- **fix(http): sign `USER_DATA` endpoints.** `DefaultBinanceHttpClient` now appends
  `timestamp` and a `signature` to any request whose `securityType` is
  `UserDataSecurityType`, treating it identically to `SignedSecurityType`. Binance
  classifies `USER_DATA` endpoints as *SIGNED*; the previous `is SignedSecurityType`
  check missed them (they are siblings in the sealed hierarchy), so every Futures
  `USER_DATA` call was sent unsigned and rejected with `-1102`. Signing is now driven
  by an exhaustive `_requiresSignature` switch over the sealed `BinanceSecurityType`,
  so any future security type must be classified before the code compiles.
- **fix(user-data): classify listenKey lifecycle as `USER_STREAM`.** The three
  `FuturesUserDataFeed` listenKey requests (obtain, keep-alive, teardown) now use
  `BinanceSecurityType.userStream` (API key only, no signature) instead of
  `userData`, so they stay unsigned once `userData` became signed.
- **fix(user-data): close the listenKey with `DELETE`.** `FuturesUserDataFeed.stop()`
  previously used `POST`, which on Binance creates/renews the key rather than closing
  it, leaving the stream alive until it expired (~60 min). It now sends `DELETE`.
- **docs(http): correct `UserDataSecurityType` documentation** to state that
  `USER_DATA` endpoints require a signature.

## 0.1.1+3

 - Bump "ash_binance_api_core" to `0.1.1+3`.

## 0.1.1+2

 - Bump "ash_binance_api_core" to `0.1.1+2`.

## 0.1.1+1

 - Bump "ash_binance_api_core" to `0.1.1+1`.

# Changelog

## 0.1.1
- Improved documentation coverage (100% API elements).
- Added formal example with dedicated pubspec.
- Updated dependencies to latest stable versions (including `pointycastle` 4.0.0).
- Renamed entry point to match package name.

## 0.1.0
- Initial release with core HTTP and WebSocket components.
- Added support for Ed25519 signing.
- Implemented rate limiting and circuit breakers.
- Added `Result` type for robust error handling.
- Integrated `BinanceTelemetrySink` for observability.
