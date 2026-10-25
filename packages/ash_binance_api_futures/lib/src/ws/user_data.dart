import 'package:ash_binance_api_core/ash_binance_api_core.dart';

/// Creates a USDⓈ-M Futures [FuturesUserDataFeed] wired to the `/private`
/// endpoint of [environment] (`<base>/private/ws/<listenKey>`).
///
/// [httpClient] must carry the API key: the listenKey lifecycle requests are
/// `USER_STREAM` (API key, no signature).
FuturesUserDataFeed createFuturesUserDataFeed({
  required BinanceEnvironment environment,
  required BinanceHttpClient httpClient,
  BinanceWebSocketProvider provider = const DefaultBinanceWebSocketProvider(),
  BinanceObservabilityHooks hooks = const BinanceObservabilityHooks(),
  ReconnectionStrategy reconnectionStrategy = const ReconnectionStrategy(),
  Duration keepAliveInterval = const Duration(minutes: 30),
}) {
  final privateUrl = environment.futuresPrivateStreamBaseUrl;
  if (privateUrl.isEmpty) {
    throw ArgumentError.value(
      environment,
      'environment',
      'has no USDⓈ-M Futures user data endpoint',
    );
  }
  return FuturesUserDataFeed(
    httpClient: httpClient,
    streamClient: WebSocketStreamClient(
      baseUrl: Uri.parse(privateUrl),
      provider: provider,
      hooks: hooks,
      reconnectionStrategy: reconnectionStrategy,
      mode: WebSocketStreamMode.raw,
    ),
    keepAliveInterval: keepAliveInterval,
  );
}
