## Unreleased

- **fix(ws): stop sending JSON `ping` requests.** `WebSocketStreamClient` sent
  `{"method":"ping"}` every `pingInterval` (3 min). Binance streams only accept
  `SUBSCRIBE`, `UNSUBSCRIBE`, `LIST_SUBSCRIPTIONS`, `SET_PROPERTY` and
  `GET_PROPERTY`: the server answered with error code 2 and closed the
  connection with code 1008, so every stream dropped and reconnected every
  three minutes. Liveness now relies on protocol ping/pong frames (answered by
  the platform) plus an inactivity watchdog (`inactivityTimeout`, default
  `3 × pingInterval` in combined mode, disabled in raw mode). The bogus
  `{"method":"pong"}` reply was removed as well.
- **fix(ws): keep the routed path of the base URL.** The combined URL replaced
  the path with `/stream`, so `wss://fstream.binance.com/market` became the
  unrouted `wss://fstream.binance.com/stream`. It now appends: `/market/stream`.
- **feat(ws): live `SUBSCRIBE`/`UNSUBSCRIBE`.** Adding or removing a stream on
  an open combined connection no longer reconnects (which left a data gap for
  every stream on it). Changes are batched into one request per
  `requestInterval` (500 ms) to stay under Binance's per-connection message
  limits, a rejected `SUBSCRIBE` surfaces as a `StateError` on that stream,
  and reconnections carry every active stream in the URL.
- **feat(ws): `WebSocketStreamMode.raw`** for single streams at
  `<base>/ws/<stream>` with unwrapped frames, the documented way to read a
  USDⓈ-M Futures user data stream. The stream name (listenKey) is redacted
  from logs and telemetry.
- **feat(env): routed USDⓈ-M Futures stream URLs.** `BinanceEnvironment` adds
  `futuresPublicStreamBaseUrl`, `futuresMarketStreamBaseUrl` and
  `futuresPrivateStreamBaseUrl` (mainnet and testnet). `futuresStreamBaseUrl`
  is deprecated: since 2026-04-23 unrouted connections only receive `/public`
  data.
- **feat(models): `Decimal.toDouble()`** for floating-point analytics.
- **feat(env): `BinanceEnvironment.demo`** for Binance Demo Trading
  (demo.binance.com): Spot on `demo-api`/`demo-stream`/`demo-ws-api` and
  USDⓈ-M Futures on `demo-fapi`/`demo-fstream`, with one API key for both.
  Futures demo and `futuresTestnet` are the same exchange (identical trades on
  `demo-fstream` and `fstream.binancefuture.com`); `spotTestnet`
  (testnet.binance.vision) is a different exchange that does not accept demo
  keys (`-2015`).
- **fix(env): Spot testnet WebSocket hosts.** `spotStreamBaseUrl` now points
  to `wss://stream.testnet.binance.vision` and `spotWsApiBaseUrl` to
  `wss://ws-api.testnet.binance.vision/ws-api/v3`; `testnet.binance.vision`
  only hosts the REST API.
- **feat(ws): `WebSocketStreamClient.connectionStates`** (`disconnected`,
  `connecting`, `connected`). Data streams stay open across reconnections, so
  this is the only signal that frames may have been missed.
- **fix(user-data): real connection status for `FuturesUserDataFeed`.** The
  first `start()` reported `reconnecting`, and `connected` was emitted when
  the subscription was requested rather than when the socket opened. Socket
  drops never reached the feed (the stream client reconnected silently), so
  `reconnecting` and `reconnectedAfterGap` were never emitted on a real drop.
  The feed now follows `connectionStates`: new `UserDataFeedStatus.connecting`
  on the first start, `connected` after the handshake, `reconnecting` on a
  drop and `reconnectedAfterGap` (reconcile via REST) when it recovers.
- **fix(user-data): no more silently dropped Futures events.** Unmodelled
  event types (for example `TRADE_LITE`, `CONDITIONAL_ORDER_TRIGGER_REJECT`)
  and known events whose payload fails to parse are delivered as
  `RawUserDataEvent` with the original payload; before, they were discarded
  or crashed the listener. `AccountUpdate` adds `reason` (`a.m`) and
  `transactionTime` (`T`).
- **BREAKING fix(user-data):** `FuturesUserDataFeed` now requires a
  `WebSocketStreamClient` in `WebSocketStreamMode.raw` (throws `ArgumentError`
  otherwise); point it at `futuresPrivateStreamBaseUrl`. A `listenKeyExpired`
  renewal failure is reported as `authFailed` instead of being an unhandled
  future error.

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
