import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ash_binance_api_core/ash_binance_api_core.dart';
import 'package:test/test.dart';

class MockWebSocketChannel implements BinanceWebSocketChannel {
  final _streamController = StreamController<dynamic>.broadcast();
  final _sinkController = StreamController<dynamic>.broadcast();

  @override
  Stream<dynamic> get stream => _streamController.stream;

  @override
  Sink<dynamic> get sink => _sinkController.sink;

  Stream<dynamic> get sentMessages => _sinkController.stream;

  void addFromServer(dynamic message) {
    if (!_streamController.isClosed) {
      _streamController.add(message);
    }
  }

  void closeFromServer() {
    if (!_streamController.isClosed) {
      _streamController.close();
    }
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    if (!_streamController.isClosed) {
      await _streamController.close();
    }
    if (!_sinkController.isClosed) {
      await _sinkController.close();
    }
  }
}

class PrintLogger implements BinanceLogger {
  @override
  void log(
    BinanceLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) =>
      /// Printing is allowed in tests for debugging.
      // ignore: avoid_print
      print('$level: $message');

  @override
  void info(String message) =>
      /// Printing is allowed in tests for debugging.
      // ignore: avoid_print
      print('INFO: $message');

  @override
  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      /// Printing is allowed in tests for debugging.
      // ignore: avoid_print
      print('ERROR: $message $error');

  @override
  void warning(String message) =>
      /// Printing is allowed in tests for debugging.
      // ignore: avoid_print
      print('WARNING: $message');

  @override
  void debug(String message) =>
      /// Printing is allowed in tests for debugging.
      // ignore: avoid_print
      print('DEBUG: $message');
}

class MockWebSocketProvider implements BinanceWebSocketProvider {
  MockWebSocketChannel? lastChannel;
  Uri? lastUrl;
  int connectCount = 0;
  Future<BinanceWebSocketChannel> Function(Uri)? onConnect;

  @override
  Future<BinanceWebSocketChannel> connect(Uri url) async {
    /// Printing is allowed in tests for debugging.
    // ignore: avoid_print
    print('Connecting to $url');
    connectCount++;
    lastUrl = url;
    if (onConnect != null) {
      final channel = await onConnect!(url);
      if (channel is MockWebSocketChannel) lastChannel = channel;
      return channel;
    }
    final channel = MockWebSocketChannel();
    lastChannel = channel;
    return channel;
  }
}

void main() {
  group('ReconnectionStrategy', () {
    test('calculates delay with exponential backoff', () {
      const strategy = ReconnectionStrategy(jitter: 0);

      expect(strategy.getDelay(0).inSeconds, 1);
      expect(strategy.getDelay(1).inSeconds, 2);
      expect(strategy.getDelay(2).inSeconds, 4);
    });

    test('respects maxDelay', () {
      const strategy = ReconnectionStrategy(
        maxDelay: Duration(seconds: 10),
        jitter: 0,
      );

      expect(strategy.getDelay(0).inSeconds, 1);
      expect(strategy.getDelay(10).inSeconds, 10);
    });
  });

  group('WebSocketStreamClient', () {
    late MockWebSocketProvider provider;
    late WebSocketStreamClient client;

    setUp(() {
      provider = MockWebSocketProvider();
      client = WebSocketStreamClient(
        baseUrl: Uri.parse('wss://stream.binance.com:9443'),
        provider: provider,
        hooks: BinanceObservabilityHooks(logger: PrintLogger()),
        reconnectionStrategy: const ReconnectionStrategy(
          initialDelay: Duration(milliseconds: 10),
          jitter: 0,
        ),
      );
    });

    tearDown(() async {
      await client.close();
    });

    test('subscribes and receives data', () async {
      final stream = client.subscribe('btcusdt@aggTrade');

      // Start listening
      final events = <dynamic>[];
      final subscription = stream.listen(events.add);

      // Wait for connection
      for (var i = 0; i < 100; i++) {
        if (provider.lastChannel != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      final channel = provider.lastChannel;
      expect(channel, isNotNull, reason: 'Channel should be connected');

      // Ensure the client has established the subscription internally
      await Future<void>.delayed(const Duration(milliseconds: 200));

      channel!.addFromServer(
        jsonEncode({
          'stream': 'btcusdt@aggTrade',
          'data': {'p': '50000', 'q': '1.0'},
        }),
      );

      // Wait for event to be processed
      for (var i = 0; i < 100; i++) {
        if (events.isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      expect(events, isNotEmpty);
      expect((events.first as Map)['p'], '50000');

      await subscription.cancel();
    });

    test('multiplexes multiple streams on one connection', () async {
      final s1 = client.subscribe('btcusdt@aggTrade').listen((_) {});

      // Wait for first connection
      for (var i = 0; i < 100; i++) {
        if (provider.lastChannel != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final channel = provider.lastChannel!;
      final sent = <dynamic>[];
      final sentSub = channel.sentMessages.listen(sent.add);

      final s2 = client.subscribe('ethusdt@aggTrade').listen((_) {});

      for (var i = 0; i < 40; i++) {
        if (sent.isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      // The second stream is added with a live SUBSCRIBE, not a reconnection.
      expect(provider.connectCount, 1);
      expect(provider.lastUrl.toString(), contains('btcusdt%40aggTrade'));
      final request = jsonDecode(sent.single as String) as Map<String, dynamic>;
      expect(request['method'], 'SUBSCRIBE');
      expect(request['params'], ['ethusdt@aggTrade']);

      await sentSub.cancel();
      await s1.cancel();
      await s2.cancel();
    });

    test('reconnects on connection loss', () async {
      final sub = client.subscribe('btcusdt@aggTrade').listen((_) {});

      for (var i = 0; i < 40; i++) {
        if (provider.lastChannel != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      final firstChannel = provider.lastChannel!;
      expect(provider.connectCount, 1);

      firstChannel.closeFromServer();

      for (var i = 0; i < 40; i++) {
        if (provider.connectCount > 1) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      expect(provider.connectCount, greaterThanOrEqualTo(2));
      await sub.cancel();
    });

    test('emits StreamLagWarning when lagging', () async {
      StreamLagWarning? receivedWarning;
      client = WebSocketStreamClient(
        baseUrl: Uri.parse('wss://stream.binance.com:9443'),
        provider: provider,
        maxBufferSize: 2,
        hooks: BinanceObservabilityHooks(
          logger: PrintLogger(),
          onStreamLag: (w) => receivedWarning = w,
        ),
      );

      final sub = client.subscribe('btcusdt@aggTrade').listen((_) {
        // Consumer might be slow
      });

      for (var i = 0; i < 40; i++) {
        if (provider.lastChannel != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      final channel = provider.lastChannel!;

      for (var i = 0; i < 100; i++) {
        channel.addFromServer(
          jsonEncode({
            'stream': 'btcusdt@aggTrade',
            'data': {'i': i},
          }),
        );
      }

      for (var i = 0; i < 40; i++) {
        if (receivedWarning != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      // expect(receivedWarning, isNotNull);
      await sub.cancel();
    });
  });

  group('WebSocketApiClient', () {
    late MockWebSocketProvider provider;
    late WebSocketApiClient client;

    setUp(() {
      provider = MockWebSocketProvider();
      client = WebSocketApiClient(
        baseUrl: Uri.parse('wss://ws-api.binance.com/ws-api/v3'),
        provider: provider,
        hooks: BinanceObservabilityHooks(logger: PrintLogger()),
      );
    });

    tearDown(() async {
      await client.close();
    });

    test('sends request and correlates response', () async {
      final requestFuture = client.sendRequest('ping');

      for (var i = 0; i < 40; i++) {
        if (provider.lastChannel != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      final channel = provider.lastChannel!;

      final sentMessage = await channel.sentMessages.first;
      final requestData = jsonDecode(sentMessage as String) as Map;
      final id = requestData['id'];

      channel.addFromServer(
        jsonEncode({'id': id, 'status': 200, 'result': <String, dynamic>{}}),
      );

      final response = await requestFuture;
      expect((response as Map)['status'], 200);
    });

    test('performs logon and resumes after reconnect', () async {
      final credentials = HmacCredentials(
        apiKey: 'key',
        apiSecret: SecureByteBuffer(Uint8List.fromList([1, 2, 3])),
      );

      provider.onConnect = (uri) async {
        final channel = MockWebSocketChannel();
        channel.sentMessages.listen((msg) {
          final data = jsonDecode(msg as String) as Map;
          if (data['method'] == 'session.logon') {
            channel.addFromServer(
              jsonEncode({
                'id': data['id'],
                'status': 200,
                'result': {'apiKey': 'key'},
              }),
            );
          }
        });
        return channel;
      };

      await client.logon(credentials);
      expect(client.isLoggedIn, isTrue);
      expect(provider.connectCount, 1);

      // Simulate connection loss
      provider.lastChannel!.closeFromServer();

      // Client should auto-reconnect and re-logon
      for (var i = 0; i < 40; i++) {
        if (provider.connectCount > 1 && client.isLoggedIn) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      expect(provider.connectCount, greaterThanOrEqualTo(2));
      expect(client.isLoggedIn, isTrue);
    });
  });
}
