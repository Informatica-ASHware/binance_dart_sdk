import 'dart:async';
import 'dart:convert';

import 'package:ash_binance_api_core/ash_binance_api_core.dart';
import 'package:test/test.dart';

/// Channel that records every frame the client sends.
class RecordingChannel implements BinanceWebSocketChannel {
  final _incoming = StreamController<dynamic>.broadcast();
  final sent = <Map<String, dynamic>>[];
  bool closed = false;

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  Sink<dynamic> get sink => _RecordingSink(this);

  void serverSends(Object message) => _incoming.add(jsonEncode(message));

  void serverCloses() => unawaited(_incoming.close());

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    closed = true;
    if (!_incoming.isClosed) await _incoming.close();
  }
}

class _RecordingSink implements Sink<dynamic> {
  _RecordingSink(this._channel);

  final RecordingChannel _channel;

  @override
  void add(dynamic data) =>
      _channel.sent.add(jsonDecode(data as String) as Map<String, dynamic>);

  @override
  void close() {}
}

class RecordingProvider implements BinanceWebSocketProvider {
  final urls = <Uri>[];
  final channels = <RecordingChannel>[];

  RecordingChannel get last => channels.last;

  @override
  Future<BinanceWebSocketChannel> connect(Uri url) async {
    urls.add(url);
    final channel = RecordingChannel();
    channels.add(channel);
    return channel;
  }
}

class CapturingLogger implements BinanceLogger {
  final lines = <String>[];

  @override
  void log(
    BinanceLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) => lines.add(message);

  @override
  void info(String message) => lines.add(message);

  @override
  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      lines.add(message);

  @override
  void warning(String message) => lines.add(message);

  @override
  void debug(String message) => lines.add(message);
}

Future<void> settle([int ms = 30]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

Future<void> waitFor(bool Function() condition) async {
  for (var i = 0; i < 100; i++) {
    if (condition()) return;
    await settle(10);
  }
  fail('condition not met in time');
}

void main() {
  late RecordingProvider provider;
  late CapturingLogger logger;

  setUp(() {
    provider = RecordingProvider();
    logger = CapturingLogger();
  });

  WebSocketStreamClient client(
    String baseUrl, {
    WebSocketStreamMode mode = WebSocketStreamMode.combined,
    Duration pingInterval = const Duration(minutes: 3),
    Duration? inactivityTimeout,
  }) => WebSocketStreamClient(
    baseUrl: Uri.parse(baseUrl),
    provider: provider,
    hooks: BinanceObservabilityHooks(logger: logger),
    mode: mode,
    pingInterval: pingInterval,
    inactivityTimeout: inactivityTimeout,
    requestInterval: const Duration(milliseconds: 20),
    reconnectionStrategy: const ReconnectionStrategy(
      initialDelay: Duration(milliseconds: 10),
      jitter: 0,
    ),
  );

  group('BinanceEnvironment Futures routes', () {
    test('mainnet exposes /public, /market and /private', () {
      const env = BinanceEnvironment.mainnet;
      expect(
        env.futuresPublicStreamBaseUrl,
        'wss://fstream.binance.com/public',
      );
      expect(
        env.futuresMarketStreamBaseUrl,
        'wss://fstream.binance.com/market',
      );
      expect(
        env.futuresPrivateStreamBaseUrl,
        'wss://fstream.binance.com/private',
      );
    });

    test('futures testnet uses the same routes on its own host', () {
      const env = BinanceEnvironment.futuresTestnet;
      expect(
        env.futuresMarketStreamBaseUrl,
        'wss://fstream.binancefuture.com/market',
      );
    });

    test('spot testnet has no futures streams', () {
      expect(BinanceEnvironment.spotTestnet.futuresMarketStreamBaseUrl, '');
    });
  });

  group('combined mode', () {
    test('keeps the routed path of the base URL', () async {
      final c = client('wss://fstream.binance.com/market');
      final sub = c.subscribe('btcusdt@kline_1m').listen((_) {});
      await waitFor(() => provider.urls.isNotEmpty);

      final url = provider.urls.single;
      expect(url.path, '/market/stream');
      expect(url.queryParameters['streams'], 'btcusdt@kline_1m');

      await sub.cancel();
      await c.close();
    });

    test('tolerates a trailing slash and an empty path', () async {
      final routed = client('wss://fstream.binancefuture.com/public/');
      final a = routed.subscribe('btcusdt@depth').listen((_) {});
      await waitFor(() => provider.urls.isNotEmpty);
      expect(provider.urls.last.path, '/public/stream');
      await a.cancel();
      await routed.close();

      final root = client('wss://stream.binance.com:9443');
      final b = root.subscribe('btcusdt@trade').listen((_) {});
      await waitFor(() => provider.urls.length == 2);
      expect(provider.urls.last.path, '/stream');
      await b.cancel();
      await root.close();
    });

    test('unwraps combined frames to the right stream', () async {
      final c = client('wss://fstream.binance.com/market');
      final received = <dynamic>[];
      final sub = c.subscribe('btcusdt@kline_1m').listen(received.add);
      await waitFor(() => provider.channels.isNotEmpty);

      provider.last.serverSends({
        'stream': 'btcusdt@kline_1m',
        'data': {'e': 'kline', 's': 'BTCUSDT'},
      });
      await waitFor(() => received.isNotEmpty);
      expect((received.single as Map)['s'], 'BTCUSDT');

      await sub.cancel();
      await c.close();
    });

    test('batches live changes into one request per flush', () async {
      final c = client('wss://fstream.binance.com/market');
      final first = c.subscribe('btcusdt@kline_1m').listen((_) {});
      await waitFor(() => provider.channels.isNotEmpty);

      final second = c.subscribe('ethusdt@kline_1m').listen((_) {});
      final third = c.subscribe('bnbusdt@kline_1m').listen((_) {});
      await waitFor(() => provider.last.sent.isNotEmpty);
      await settle(60);

      expect(provider.urls, hasLength(1), reason: 'no reconnection');
      expect(provider.last.sent, hasLength(1));
      expect(provider.last.sent.single['method'], 'SUBSCRIBE');
      expect(
        provider.last.sent.single['params'],
        unorderedEquals(['ethusdt@kline_1m', 'bnbusdt@kline_1m']),
      );

      await second.cancel();
      await waitFor(() => provider.last.sent.length == 2);
      expect(provider.last.sent.last['method'], 'UNSUBSCRIBE');
      expect(provider.last.sent.last['params'], ['ethusdt@kline_1m']);

      await first.cancel();
      await third.cancel();
      await c.close();
    });

    test('a subscribe cancelled before the flush sends nothing', () async {
      final c = client('wss://fstream.binance.com/market');
      final first = c.subscribe('btcusdt@kline_1m').listen((_) {});
      await waitFor(() => provider.channels.isNotEmpty);

      final brief = c.subscribe('ethusdt@kline_1m').listen((_) {});
      await brief.cancel();
      await settle(80);

      expect(provider.last.sent, isEmpty);

      await first.cancel();
      await c.close();
    });

    test('a rejected SUBSCRIBE surfaces as an error on that stream', () async {
      final c = client('wss://fstream.binance.com/market');
      final first = c.subscribe('btcusdt@kline_1m').listen((_) {});
      await waitFor(() => provider.channels.isNotEmpty);

      final errors = <Object>[];
      final bad = c
          .subscribe('btcusdt@depth')
          .listen((_) {}, onError: errors.add);
      await waitFor(() => provider.last.sent.isNotEmpty);

      final id = provider.last.sent.single['id'] as int;
      provider.last.serverSends({
        'error': {'code': 2, 'msg': 'Invalid request'},
        'id': id,
      });
      await waitFor(() => errors.isNotEmpty);

      expect(errors.single, isA<StateError>());
      expect(c.activeStreams, {'btcusdt@kline_1m'});

      await bad.cancel();
      await first.cancel();
      await c.close();
    });

    test('reconnects with every active stream in the URL', () async {
      final c = client('wss://fstream.binance.com/market');
      final a = c.subscribe('btcusdt@kline_1m').listen((_) {});
      await waitFor(() => provider.channels.isNotEmpty);
      final b = c.subscribe('ethusdt@kline_1m').listen((_) {});
      await waitFor(() => provider.last.sent.isNotEmpty);

      provider.last.serverCloses();
      await waitFor(() => provider.urls.length == 2);

      expect(
        provider.urls.last.queryParameters['streams']!.split('/'),
        unorderedEquals(['btcusdt@kline_1m', 'ethusdt@kline_1m']),
      );
      expect(provider.last.sent, isEmpty, reason: 'URL already has them');

      await a.cancel();
      await b.cancel();
      await c.close();
    });

    test('never sends JSON ping requests', () async {
      final c = client(
        'wss://fstream.binance.com/market',
        pingInterval: const Duration(milliseconds: 20),
      );
      final sub = c.subscribe('btcusdt@kline_1m').listen((_) {});
      await waitFor(() => provider.channels.isNotEmpty);

      for (var i = 0; i < 5; i++) {
        provider.last.serverSends({
          'stream': 'btcusdt@kline_1m',
          'data': {'e': 'kline'},
        });
        await settle(15);
      }

      expect(provider.last.sent, isEmpty);
      expect(provider.urls, hasLength(1));

      await sub.cancel();
      await c.close();
    });

    test('inactivity watchdog forces a reconnection', () async {
      final c = client(
        'wss://fstream.binance.com/market',
        pingInterval: const Duration(milliseconds: 20),
        inactivityTimeout: const Duration(milliseconds: 50),
      );
      final sub = c.subscribe('btcusdt@kline_1m').listen((_) {});
      await waitFor(() => provider.channels.isNotEmpty);

      await waitFor(() => provider.urls.length >= 2);
      expect(provider.channels.first.closed, isTrue);
      expect(provider.channels.first.sent, isEmpty);

      await sub.cancel();
      await c.close();
    });
  });

  group('raw mode', () {
    const listenKey = 'pqia91ma19a5s61cv6a81va65sdf19v8a65a1a5s61cv6a81va65sd';

    test('connects to <base>/ws/<stream> and delivers raw frames', () async {
      final c = client(
        'wss://fstream.binance.com/private',
        mode: WebSocketStreamMode.raw,
      );
      final received = <dynamic>[];
      final sub = c.subscribe(listenKey).listen(received.add);
      await waitFor(() => provider.channels.isNotEmpty);

      expect(
        provider.urls.single.toString(),
        'wss://fstream.binance.com/private/ws/$listenKey',
      );

      provider.last.serverSends({'e': 'ORDER_TRADE_UPDATE', 'T': 1});
      await waitFor(() => received.isNotEmpty);
      expect((received.single as Map)['e'], 'ORDER_TRADE_UPDATE');

      await sub.cancel();
      await c.close();
    });

    test('redacts the listenKey from logs', () async {
      final c = client(
        'wss://fstream.binance.com/private',
        mode: WebSocketStreamMode.raw,
      );
      final sub = c.subscribe(listenKey).listen((_) {});
      await waitFor(() => provider.channels.isNotEmpty);

      expect(logger.lines.join('\n'), isNot(contains(listenKey)));
      expect(
        logger.lines.join('\n'),
        contains('wss://fstream.binance.com/private/ws/***65sd'),
      );

      await sub.cancel();
      await c.close();
    });

    test('rejects a second concurrent stream', () async {
      final c = client(
        'wss://fstream.binance.com/private',
        mode: WebSocketStreamMode.raw,
      );
      final first = c.subscribe(listenKey).listen((_) {});
      await waitFor(() => provider.channels.isNotEmpty);

      final errors = <Object>[];
      final second = c
          .subscribe('another-key')
          .listen((_) {}, onError: errors.add);
      await waitFor(() => errors.isNotEmpty);

      expect(errors.single, isA<StateError>());
      expect(provider.urls, hasLength(1));

      await second.cancel();
      await first.cancel();
      await c.close();
    });

    test('switching streams reconnects to the new one', () async {
      final c = client(
        'wss://fstream.binance.com/private',
        mode: WebSocketStreamMode.raw,
      );
      final first = c.subscribe('old-key').listen((_) {});
      await waitFor(() => provider.channels.isNotEmpty);

      await first.cancel();
      final second = c.subscribe('new-key').listen((_) {});
      await waitFor(() => provider.urls.length == 2);

      expect(provider.urls.last.path, '/private/ws/new-key');
      expect(provider.channels.first.closed, isTrue);

      await second.cancel();
      await c.close();
    });

    test('has no inactivity watchdog by default', () {
      final c = client(
        'wss://fstream.binance.com/private',
        mode: WebSocketStreamMode.raw,
      );
      expect(c.inactivityTimeout, isNull);
      final combined = client('wss://fstream.binance.com/market');
      expect(combined.inactivityTimeout, const Duration(minutes: 9));
    });
  });

  test('connectionStates follows the socket through a drop', () async {
    final c = client('wss://fstream.binance.com/market');
    final states = <WebSocketConnectionState>[];
    final stateSub = c.connectionStates.listen(states.add);
    final sub = c.subscribe('btcusdt@kline_1m').listen((_) {});
    await waitFor(() => provider.channels.isNotEmpty);
    expect(c.connectionState, WebSocketConnectionState.connected);

    provider.last.serverCloses();
    await waitFor(() => provider.urls.length == 2);
    await waitFor(
      () => c.connectionState == WebSocketConnectionState.connected,
    );

    expect(states, [
      WebSocketConnectionState.connecting,
      WebSocketConnectionState.connected,
      WebSocketConnectionState.disconnected,
      WebSocketConnectionState.connecting,
      WebSocketConnectionState.connected,
    ]);

    await sub.cancel();
    await c.close();
    await stateSub.cancel();
  });

  test('Decimal.toDouble converts exactly representable values', () {
    expect(Decimal.parse('67543.10').toDouble(), 67543.1);
    expect(Decimal.parse('-0.5').toDouble(), -0.5);
    expect(Decimal.zero.toDouble(), 0);
  });
}
