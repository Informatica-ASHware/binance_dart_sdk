## Unreleased

- **feat(ws): route streams to `/public` and `/market`.** Binance split the
  USDⓈ-M Futures WebSocket on 2026-03-06 and retired the unrouted URLs on
  2026-04-23: klines, mark price, tickers and the rest of `/market` stopped
  pushing on `wss://fstream.binance.com/stream`. `FuturesStreamRoute.of`
  classifies each stream (order book streams → `/public`, everything else →
  `/market`), and `BinanceFuturesStreamClient.forEnvironment` and
  `BinanceFuturesStreamClient.routed` keep one connection per route. The
  single-client constructor is deprecated.
- **feat(ws): `createFuturesUserDataFeed`** builds a `FuturesUserDataFeed`
  on `wss://fstream.binance.com/private/ws/<listenKey>`.
- **BREAKING feat(ws): typed klines.** `BinanceFuturesStreamClient.kline`
  returns `Stream<FuturesKlineEvent>` instead of `Stream<dynamic>`; raw maps
  remain available through `subscribe`.
- **BREAKING feat(rest): typed klines.** `BinanceFuturesMarketDataRest.klines`
  returns `List<FuturesKline>` (UTC times, `Decimal` prices, `isClosed`
  computed for the forming candle) instead of `List<dynamic>`.
- Requires the matching `ash_binance_api_core` release (routed URLs,
  `WebSocketStreamMode`, `Decimal.toDouble`).

## 0.1.0+1

# Changelog

## 0.1.0 - 2026-04-27
- Initial release of `ash_binance_api_futures`.
- Support for Binance USD-M Futures REST API (Account, Trade, Market Data).
- Support for Binance Futures WebSockets (Streams and API).
- Full coverage of positions, leverage, and margin type management.
- Integration with `ash_binance_api_core` for robust transport.
