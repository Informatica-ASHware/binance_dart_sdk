import 'package:ash_binance_api_core/ash_binance_api_core.dart';
import 'package:ash_binance_api_futures/src/models/kline.dart';
import 'package:ash_binance_api_futures/src/ws/routing.dart';

/// WebSocket stream client for Binance USDⓈ-M Futures market data.
///
/// Routes every stream to the endpoint Binance serves it from: order book
/// streams to `/public`, everything else to `/market` (see
/// [FuturesStreamRoute]). Each route keeps its own connection, as Binance
/// recommends.
class BinanceFuturesStreamClient {
  /// Creates a client that sends every stream through [client].
  ///
  /// Kept for compatibility: since 2026-04-23 a single connection only
  /// receives the streams of its own route.
  @Deprecated(
    'Use BinanceFuturesStreamClient.forEnvironment or '
    'BinanceFuturesStreamClient.routed: since 2026-04-23 Binance serves '
    'Futures streams on separate /public and /market endpoints.',
  )
  BinanceFuturesStreamClient(WebSocketStreamClient client)
    : _public = client,
      _market = client;

  /// Creates a client over one [WebSocketStreamClient] per route.
  BinanceFuturesStreamClient.routed({
    required WebSocketStreamClient public,
    required WebSocketStreamClient market,
  }) : _public = public,
       _market = market;

  /// Creates the `/public` and `/market` connections for [environment].
  ///
  /// Throws an [ArgumentError] if [environment] has no USDⓈ-M Futures
  /// streams.
  factory BinanceFuturesStreamClient.forEnvironment(
    BinanceEnvironment environment, {
    BinanceWebSocketProvider provider = const DefaultBinanceWebSocketProvider(),
    BinanceObservabilityHooks hooks = const BinanceObservabilityHooks(),
    ReconnectionStrategy reconnectionStrategy = const ReconnectionStrategy(),
  }) {
    WebSocketStreamClient build(FuturesStreamRoute route) {
      final url = route.baseUrl(environment);
      if (url.isEmpty) {
        throw ArgumentError.value(
          environment,
          'environment',
          'has no USDⓈ-M Futures streams',
        );
      }
      return WebSocketStreamClient(
        baseUrl: Uri.parse(url),
        provider: provider,
        hooks: hooks,
        reconnectionStrategy: reconnectionStrategy,
      );
    }

    return BinanceFuturesStreamClient.routed(
      public: build(FuturesStreamRoute.public),
      market: build(FuturesStreamRoute.market),
    );
  }

  final WebSocketStreamClient _public;
  final WebSocketStreamClient _market;

  /// The connection that serves [route].
  WebSocketStreamClient clientFor(FuturesStreamRoute route) => switch (route) {
    FuturesStreamRoute.public => _public,
    FuturesStreamRoute.market => _market,
  };

  /// Subscribe to a single stream on the endpoint that serves it.
  Stream<dynamic> subscribe(String stream) =>
      clientFor(FuturesStreamRoute.of(stream)).subscribe(stream);

  /// Aggregate Trade Stream.
  Stream<dynamic> aggTrade(Symbol symbol) =>
      subscribe('${symbol.value.toLowerCase()}@aggTrade');

  /// Mark Price Stream.
  Stream<dynamic> markPrice(Symbol symbol, {bool fast = false}) =>
      subscribe('${symbol.value.toLowerCase()}@markPrice${fast ? '@1s' : ''}');

  /// All Market Mark Price Stream.
  Stream<dynamic> allMarkPrice({bool fast = false}) =>
      subscribe('!markPrice@arr${fast ? '@1s' : ''}');

  /// Kline/Candlestick Stream, typed.
  ///
  /// Binance pushes the forming candle repeatedly; an event with
  /// `kline.isClosed == true` is final for its `openTime`.
  Stream<FuturesKlineEvent> kline(Symbol symbol, Interval interval) =>
      subscribe('${symbol.value.toLowerCase()}@kline_${interval.value}').map(
        (data) =>
            FuturesKlineEvent.fromJson(Map<String, dynamic>.from(data as Map)),
      );

  /// Continuous Contract Kline Stream.
  Stream<dynamic> continuousKline(
    Symbol pair,
    String contractType,
    Interval interval,
  ) => subscribe(
    '${pair.value.toLowerCase()}_${contractType.toLowerCase()}'
    '@continuousKline_${interval.value}',
  );

  /// Individual Symbol Mini Ticker Stream.
  Stream<dynamic> miniTicker(Symbol symbol) =>
      subscribe('${symbol.value.toLowerCase()}@miniTicker');

  /// Individual Symbol Ticker Stream.
  Stream<dynamic> ticker(Symbol symbol) =>
      subscribe('${symbol.value.toLowerCase()}@ticker');

  /// Individual Symbol Book Ticker Stream (`/public`).
  Stream<dynamic> bookTicker(Symbol symbol) =>
      subscribe('${symbol.value.toLowerCase()}@bookTicker');

  /// Liquidation Order Stream.
  Stream<dynamic> liquidationOrder(Symbol symbol) =>
      subscribe('${symbol.value.toLowerCase()}@forceOrder');

  /// All Market Liquidation Order Stream.
  Stream<dynamic> allLiquidationOrders() => subscribe('!forceOrder@arr');

  /// Partial Book Depth Stream (`/public`).
  Stream<dynamic> partialDepth(Symbol symbol, int levels, {String? speed}) =>
      subscribe(
        '${symbol.value.toLowerCase()}@depth$levels'
        '${speed != null ? '@$speed' : ''}',
      );

  /// Diff. Book Depth Stream (`/public`).
  Stream<dynamic> diffDepth(Symbol symbol, {String? speed}) => subscribe(
    '${symbol.value.toLowerCase()}@depth'
    '${speed != null ? '@$speed' : ''}',
  );

  /// Index Price Stream.
  Stream<dynamic> indexPrice(Symbol pair, {bool fast = false}) =>
      subscribe('${pair.value.toLowerCase()}@indexPrice${fast ? '@1s' : ''}');

  /// Asset Index Stream.
  Stream<dynamic> assetIndex(Asset asset) =>
      subscribe('${asset.value.toLowerCase()}@assetIndex');

  /// Symbol Contract Info Stream.
  Stream<dynamic> contractInfo() => subscribe('!contractInfo');

  /// Closes both connections.
  Future<void> close() async {
    await _market.close();
    if (!identical(_public, _market)) await _public.close();
  }
}
