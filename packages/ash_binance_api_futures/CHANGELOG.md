## 0.2.0

- **BREAKING fix(models): make `FuturesPosition` match `GET /fapi/v2/positionRisk`.**
  The model was shaped after the `positions` array of `GET /fapi/v2/account`, but it
  is only ever built from position risk payloads, which report a different set of
  fields. Parsing a real response threw
  `type 'Null' is not a subtype of type 'String' in type cast`. Specifically:
  - `initialMargin`, `maintMargin`, `positionInitialMargin` and
    `openOrderInitialMargin` are **not reported** by `/fapi/v2/positionRisk` and are
    now `Decimal?`. A `null` means "not reported by this endpoint" and is
    deliberately distinct from a reported zero. **This is the breaking change**:
    reading these fields now requires null handling.
  - Unrealized profit is read from `unRealizedProfit` (the spelling position risk
    actually uses), falling back to `unrealizedProfit` for account-style payloads.
  - `isolated` is derived from `marginType` when the payload has no explicit flag,
    and `marginType` now accepts both the `"isolated"`/`"cross"` spelling used by
    position risk and the `"ISOLATED"`/`"CROSSED"` spelling used by the trading
    endpoints.
  - A missing required field now throws a `FormatException` naming that field
    instead of an opaque cast error.
- **BREAKING fix(models): `FuturesOrder.time` is now `DateTime?`.** Order placement
  (`POST /fapi/v1/order`) and cancellation (`DELETE /fapi/v1/order`) responses do not
  report `time`, only `updateTime`, so `newOrder()` and `cancelOrder()` threw
  `type 'Null' is not a subtype of type 'int' in type cast` on every successful call.
  The query endpoints do report it. `null` means "not reported by this endpoint".
- **fix(models): `FuturesOrder` tolerates an unknown `positionSide`.** The lookup had
  no `orElse` and threw a `StateError` on any value outside the enum; it now falls
  back to `PositionSide.both`, matching the rest of the package.
- **feat(models): expose `breakEvenPrice` and `isAutoAddMargin`**, both reported by
  `/fapi/v2/positionRisk` and previously discarded. `adlQuantile` also accepts the
  `adl` key used by `/fapi/v3/positionRisk`.
- **fix(rest): keep parse failures inside the `Result`.** `getPositionRisk` and
  `getIncomeHistory` declare `Result<..., BinanceError>`, but a malformed payload
  threw out of the awaited future and surfaced as an unhandled exception. Both now
  return `Result.failure(BinanceParseError(...))`.
- **build: require `ash_binance_api_core: ^0.1.2+1`.** Futures `USER_DATA` endpoints
  only work with the core that signs them; the previous `^0.1.1+3` constraint could
  resolve to a core that sent them unsigned (rejected with `-1102`).

## 0.1.0+1

# Changelog

## 0.1.0 - 2026-04-27
- Initial release of `ash_binance_api_futures`.
- Support for Binance USD-M Futures REST API (Account, Trade, Market Data).
- Support for Binance Futures WebSockets (Streams and API).
- Full coverage of positions, leverage, and margin type management.
- Integration with `ash_binance_api_core` for robust transport.
