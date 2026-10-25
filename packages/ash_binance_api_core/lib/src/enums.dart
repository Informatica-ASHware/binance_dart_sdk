/// Timeframe intervals aligned with Binance.
enum Interval {
  /// 1 second
  s1('1s'),

  /// 1 minute
  m1('1m'),

  /// 3 minutes
  m3('3m'),

  /// 5 minutes
  m5('5m'),

  /// 15 minutes
  m15('15m'),

  /// 30 minutes
  m30('30m'),

  /// 1 hour
  h1('1h'),

  /// 2 hours
  h2('2h'),

  /// 4 hours
  h4('4h'),

  /// 6 hours
  h6('6h'),

  /// 8 hours
  h8('8h'),

  /// 12 hours
  h12('12h'),

  /// 1 day
  d1('1d'),

  /// 3 days
  d3('3d'),

  /// 1 week
  w1('1w'),

  /// 1 month
  mo1('1M');

  const Interval(this.value);

  /// The string representation of the interval used by Binance API.
  final String value;

  @override
  String toString() => value;
}

/// Binance API environments and their base URLs.
enum BinanceEnvironment {
  /// Production environment.
  mainnet(
    spotBaseUrl: 'https://api.binance.com',
    futuresBaseUrl: 'https://fapi.binance.com',
  ),

  /// Testnet for Spot trading.
  spotTestnet(
    spotBaseUrl: 'https://testnet.binance.vision',
    futuresBaseUrl: '',
  ),

  /// Testnet for Futures trading.
  ///
  /// Same exchange as the Futures side of [demo]: both hosts serve the same
  /// trades and accept the same API keys (created on demo.binance.com).
  futuresTestnet(
    spotBaseUrl: '',
    futuresBaseUrl: 'https://testnet.binancefuture.com',
  ),

  /// Binance Demo Trading (demo.binance.com): Spot and USDⓈ-M Futures with
  /// realistic market data and one API key for both.
  ///
  /// Not to be confused with [spotTestnet] (testnet.binance.vision), a
  /// separate exchange whose keys are created on that site.
  demo(
    spotBaseUrl: 'https://demo-api.binance.com',
    futuresBaseUrl: 'https://demo-fapi.binance.com',
  );

  const BinanceEnvironment({
    required this.spotBaseUrl,
    required this.futuresBaseUrl,
  });

  /// Base URL for Spot API.
  final String spotBaseUrl;

  /// Base URL for Futures API.
  final String futuresBaseUrl;

  /// WebSocket base URL for Spot streams.
  ///
  /// The Spot testnet serves streams from `stream.testnet.binance.vision`;
  /// `testnet.binance.vision` only hosts the REST API.
  String get spotStreamBaseUrl => switch (this) {
    BinanceEnvironment.mainnet => 'wss://stream.binance.com:9443',
    BinanceEnvironment.spotTestnet => 'wss://stream.testnet.binance.vision',
    BinanceEnvironment.futuresTestnet => '',
    // Binance documents ports 443 and 9443; 443 passes more firewalls.
    BinanceEnvironment.demo => 'wss://demo-stream.binance.com',
  };

  /// Unrouted root of the USDⓈ-M Futures WebSocket streams.
  String get _futuresStreamRoot => switch (this) {
    BinanceEnvironment.mainnet => 'wss://fstream.binance.com',
    BinanceEnvironment.spotTestnet => '',
    BinanceEnvironment.futuresTestnet => 'wss://fstream.binancefuture.com',
    BinanceEnvironment.demo => 'wss://demo-fstream.binance.com',
  };

  String _futuresRoute(String path) {
    final root = _futuresStreamRoot;
    return root.isEmpty ? '' : '$root$path';
  }

  /// Unrouted WebSocket root for USDⓈ-M Futures streams.
  ///
  /// Since 2026-04-23 Binance only serves `/public` data on unrouted
  /// connections; `/market` streams (klines, mark price, tickers...) and user
  /// data stop pushing there.
  @Deprecated(
    'Unrouted USDⓈ-M Futures connections only receive /public data since '
    '2026-04-23. Use futuresPublicStreamBaseUrl, futuresMarketStreamBaseUrl '
    'or futuresPrivateStreamBaseUrl.',
  )
  String get futuresStreamBaseUrl => _futuresStreamRoot;

  /// WebSocket base URL for high-frequency USDⓈ-M Futures public data
  /// (`bookTicker`, `!bookTicker`, `depth`).
  String get futuresPublicStreamBaseUrl => _futuresRoute('/public');

  /// WebSocket base URL for regular USDⓈ-M Futures market data (`kline`,
  /// `aggTrade`, `markPrice`, tickers, liquidations...).
  String get futuresMarketStreamBaseUrl => _futuresRoute('/market');

  /// WebSocket base URL for USDⓈ-M Futures user data streams
  /// (`<base>/ws/<listenKey>`).
  String get futuresPrivateStreamBaseUrl => _futuresRoute('/private');

  /// WebSocket base URL for Spot API.
  String get spotWsApiBaseUrl => switch (this) {
    BinanceEnvironment.mainnet => 'wss://ws-api.binance.com/ws-api/v3',
    BinanceEnvironment.spotTestnet =>
      'wss://ws-api.testnet.binance.vision/ws-api/v3',
    BinanceEnvironment.futuresTestnet => '',
    BinanceEnvironment.demo => 'wss://demo-ws-api.binance.com/ws-api/v3',
  };

  /// WebSocket base URL for Futures API.
  String get futuresWsApiBaseUrl => switch (this) {
    BinanceEnvironment.mainnet => 'wss://ws-fapi.binance.com/ws-fapi/v1',
    BinanceEnvironment.spotTestnet => '',
    BinanceEnvironment.futuresTestnet =>
      'wss://testnet.binancefuture.com/ws-fapi/v1',
    // Demo Futures is the Futures testnet exchange; it has no WebSocket API
    // host of its own.
    BinanceEnvironment.demo => 'wss://testnet.binancefuture.com/ws-fapi/v1',
  };
}
