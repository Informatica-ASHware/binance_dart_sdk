import 'dart:async';

import 'package:ash_binance_api_core/ash_binance_api_core.dart';
import 'package:ash_binance_api_futures/ash_binance_api_futures.dart';
import 'package:test/test.dart';

class _Channel implements BinanceWebSocketChannel {
  final _incoming = StreamController<dynamic>.broadcast();

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  Sink<dynamic> get sink => StreamController<dynamic>();

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    if (!_incoming.isClosed) await _incoming.close();
  }
}

class _RecordingProvider implements BinanceWebSocketProvider {
  final urls = <Uri>[];

  @override
  Future<BinanceWebSocketChannel> connect(Uri url) async {
    urls.add(url);
    return _Channel();
  }
}

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 100; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('condition not met in time');
}

void main() {
  group('FuturesStreamRoute.of', () {
    test('order book streams are public', () {
      for (final name in [
        'btcusdt@bookTicker',
        '!bookTicker',
        'btcusdt@depth',
        'btcusdt@depth@100ms',
        'btcusdt@depth20@500ms',
        'BTCUSDT@depth5',
      ]) {
        expect(
          FuturesStreamRoute.of(name),
          FuturesStreamRoute.public,
          reason: name,
        );
      }
    });

    test('everything else is market', () {
      for (final name in [
        'btcusdt@kline_1m',
        'btcusdt_perpetual@continuousKline_1m',
        'btcusdt@aggTrade',
        'btcusdt@markPrice@1s',
        '!markPrice@arr',
        'btcusdt@miniTicker',
        '!ticker@arr',
        'btcusdt@forceOrder',
        '!contractInfo',
        '!assetIndex@arr',
      ]) {
        expect(
          FuturesStreamRoute.of(name),
          FuturesStreamRoute.market,
          reason: name,
        );
      }
    });
  });

  test('forEnvironment connects each route to its own endpoint', () async {
    final provider = _RecordingProvider();
    final client = BinanceFuturesStreamClient.forEnvironment(
      BinanceEnvironment.mainnet,
      provider: provider,
    );

    final kline = client.subscribe('btcusdt@kline_1m').listen((_) {});
    final depth = client.subscribe('btcusdt@depth5').listen((_) {});
    await _waitFor(() => provider.urls.length == 2);

    final paths = provider.urls.map((u) => u.path).toSet();
    expect(paths, {'/market/stream', '/public/stream'});
    expect(provider.urls.every((u) => u.host == 'fstream.binance.com'), isTrue);

    await kline.cancel();
    await depth.cancel();
    await client.close();
  });

  test('forEnvironment rejects an environment without Futures', () {
    expect(
      () => BinanceFuturesStreamClient.forEnvironment(
        BinanceEnvironment.spotTestnet,
      ),
      throwsArgumentError,
    );
  });

  test('createFuturesUserDataFeed uses /private in raw mode', () async {
    final provider = _RecordingProvider();
    final feed = createFuturesUserDataFeed(
      environment: BinanceEnvironment.mainnet,
      httpClient: _ListenKeyHttpClient(),
      provider: provider,
    );

    await feed.start();
    await _waitFor(() => provider.urls.isNotEmpty);

    expect(
      provider.urls.single.toString(),
      'wss://fstream.binance.com/private/ws/test-listen-key',
    );
    await feed.stop();
  });
}

/// Answers every request with a listenKey.
class _ListenKeyHttpClient implements BinanceHttpClient {
  @override
  Future<Result<dynamic, BinanceError>> send(BinanceRequest request) async =>
      const Result.success({'listenKey': 'test-listen-key'});

  @override
  void addInterceptor(BinanceInterceptor interceptor) {}
}
