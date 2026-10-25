import 'dart:async';
import 'dart:convert';

import 'package:ash_binance_api_core/ash_binance_api_core.dart';
import 'package:test/test.dart';

/// Socket controlled by the test: it can push frames and drop the connection.
class _Socket implements BinanceWebSocketChannel {
  final _incoming = StreamController<dynamic>.broadcast();

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  Sink<dynamic> get sink => StreamController<dynamic>();

  void push(Map<String, dynamic> event) => _incoming.add(jsonEncode(event));

  void drop() => unawaited(_incoming.close());

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    if (!_incoming.isClosed) await _incoming.close();
  }
}

class _Provider implements BinanceWebSocketProvider {
  final sockets = <_Socket>[];

  @override
  Future<BinanceWebSocketChannel> connect(Uri url) async {
    final socket = _Socket();
    sockets.add(socket);
    return socket;
  }
}

class _ListenKeyClient implements BinanceHttpClient {
  @override
  Future<Result<dynamic, BinanceError>> send(BinanceRequest request) async =>
      const Result.success({'listenKey': 'key-123'});

  @override
  void addInterceptor(BinanceInterceptor interceptor) {}
}

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 200; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('condition not met in time');
}

void main() {
  late _Provider provider;
  late FuturesUserDataFeed feed;
  late List<UserDataFeedStatus> statuses;
  late List<UserDataEvent> events;

  setUp(() {
    provider = _Provider();
    feed = FuturesUserDataFeed(
      httpClient: _ListenKeyClient(),
      streamClient: WebSocketStreamClient(
        baseUrl: Uri.parse('wss://fstream.binance.com/private'),
        provider: provider,
        mode: WebSocketStreamMode.raw,
        reconnectionStrategy: const ReconnectionStrategy(
          initialDelay: Duration(milliseconds: 10),
          jitter: 0,
        ),
      ),
    );
    statuses = [];
    events = [];
    feed.status.listen(statuses.add);
    feed.events.listen(events.add);
  });

  tearDown(() => feed.stop());

  test(
    'first start reports connecting, then connected when the socket opens',
    () async {
      await feed.start();
      await _waitFor(() => statuses.length >= 2);

      expect(statuses, [
        isA<UserDataFeedConnecting>(),
        isA<UserDataFeedConnected>(),
      ]);
    },
  );

  test(
    'a dropped socket reports reconnecting and the gap on recovery',
    () async {
      await feed.start();
      await _waitFor(() => provider.sockets.length == 1);
      await _waitFor(
        () => statuses.whereType<UserDataFeedConnected>().isNotEmpty,
      );

      provider.sockets.single.drop();
      await _waitFor(() => provider.sockets.length == 2);
      await _waitFor(
        () => statuses.whereType<UserDataFeedReconnectedAfterGap>().isNotEmpty,
      );

      expect(statuses.map((s) => s.runtimeType), [
        UserDataFeedConnecting,
        UserDataFeedConnected,
        UserDataFeedReconnecting,
        UserDataFeedConnected,
        UserDataFeedReconnectedAfterGap,
      ]);
    },
  );

  test('ACCOUNT_UPDATE carries the reason and transaction time', () async {
    await feed.start();
    await _waitFor(() => provider.sockets.isNotEmpty);

    provider.sockets.single.push({
      'e': 'ACCOUNT_UPDATE',
      'E': 1792873895000,
      'T': 1792873894990,
      'a': {
        'm': 'ADMIN_DEPOSIT',
        'B': [
          {'a': 'USDT', 'wb': '5000.00', 'cw': '5000.00', 'bc': '5000.00'},
        ],
        'P': <Map<String, dynamic>>[],
      },
    });
    await _waitFor(() => events.isNotEmpty);

    final update = events.single as AccountUpdate;
    expect(update.reason, 'ADMIN_DEPOSIT');
    expect(update.transactionTime!.millisecondsSinceEpoch, 1792873894990);
    expect(update.balances.single.free, Decimal.parse('5000'));
  });

  test('unmodelled event types arrive as RawUserDataEvent', () async {
    await feed.start();
    await _waitFor(() => provider.sockets.isNotEmpty);

    provider.sockets.single.push({'e': 'TRADE_LITE', 'E': 1, 's': 'BTCUSDT'});
    await _waitFor(() => events.isNotEmpty);

    final raw = events.single as RawUserDataEvent;
    expect(raw.type, 'TRADE_LITE');
    expect(raw.payload['s'], 'BTCUSDT');
    expect(raw.parseError, isNull);
  });

  test('a known event that fails to parse is delivered, not lost', () async {
    await feed.start();
    await _waitFor(() => provider.sockets.isNotEmpty);

    provider.sockets.single.push({
      'e': 'ORDER_TRADE_UPDATE',
      'E': 1,
      'T': 1,
      'o': {'s': 'BTCUSDT'},
    });
    await _waitFor(() => events.isNotEmpty);

    final raw = events.single as RawUserDataEvent;
    expect(raw.type, 'ORDER_TRADE_UPDATE');
    expect(raw.parseError, isNotNull);
  });

  test('stop() does not report a reconnection', () async {
    await feed.start();
    await _waitFor(
      () => statuses.whereType<UserDataFeedConnected>().isNotEmpty,
    );
    final before = statuses.length;

    await feed.stop();
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(statuses.length, before);
  });
}
