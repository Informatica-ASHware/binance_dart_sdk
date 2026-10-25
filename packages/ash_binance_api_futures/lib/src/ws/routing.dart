import 'package:ash_binance_api_core/ash_binance_api_core.dart';

/// Routed WebSocket endpoint that serves a USDⓈ-M Futures market stream.
///
/// Since 2026-04-23 Binance serves each stream only on its routed endpoint;
/// combining streams of different routes on one connection silently drops the
/// ones that do not belong to it.
enum FuturesStreamRoute {
  /// High-frequency public data: `<symbol>@bookTicker`, `!bookTicker`,
  /// `<symbol>@depth<levels>` and `<symbol>@depth` (with `@100ms`/`@500ms`).
  public,

  /// Regular market data: klines, aggregate trades, mark price, tickers,
  /// liquidations, composite index, contract info, asset index...
  market;

  /// Classifies [streamName] by Binance's endpoint mapping.
  static FuturesStreamRoute of(String streamName) {
    final name = streamName.toLowerCase();
    if (name == '!bookticker' ||
        name.contains('@bookticker') ||
        name.contains('@depth')) {
      return FuturesStreamRoute.public;
    }
    return FuturesStreamRoute.market;
  }

  /// Base URL of this route in [environment].
  String baseUrl(BinanceEnvironment environment) => switch (this) {
    FuturesStreamRoute.public => environment.futuresPublicStreamBaseUrl,
    FuturesStreamRoute.market => environment.futuresMarketStreamBaseUrl,
  };
}
