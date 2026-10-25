import 'dart:async';
import 'dart:convert';

import 'package:ash_binance_api_core/src/observability.dart';
import 'package:ash_binance_api_core/src/ws/base.dart';

/// How a [WebSocketStreamClient] addresses streams on the server.
enum WebSocketStreamMode {
  /// Combined streams: `<base>/stream?streams=a/b/c`.
  ///
  /// Every frame arrives wrapped as `{"stream": "<name>", "data": {...}}`, so
  /// one connection can carry many streams. Streams added or removed while
  /// connected are sent as live `SUBSCRIBE`/`UNSUBSCRIBE` requests instead of
  /// reconnecting.
  combined,

  /// Raw single stream: `<base>/ws/<stream>`.
  ///
  /// Frames arrive unwrapped. Only one stream can be active at a time. This is
  /// the documented way to consume a USDⓈ-M Futures user data stream
  /// (`wss://fstream.binance.com/private/ws/<listenKey>`), and the stream name
  /// (the listenKey) is redacted from logs and telemetry.
  raw,
}

/// Transport state of a [WebSocketStreamClient] connection.
enum WebSocketConnectionState {
  /// No open socket (initial state, after a drop, or after [close]).
  disconnected,

  /// Opening the socket and waiting for the WebSocket handshake.
  connecting,

  /// Handshake completed; frames can flow.
  connected,
}

/// Client for Binance WebSocket Streams (unidirectional data feeds).
///
/// The base URL may include a routed path. Since 2026-04-23 USDⓈ-M Futures
/// only serves market data on `wss://fstream.binance.com/public` and
/// `wss://fstream.binance.com/market`, and user data on
/// `wss://fstream.binance.com/private`; the path of [baseUrl] is preserved
/// when building the connection URL.
///
/// Liveness relies on the WebSocket protocol: Binance sends ping frames and
/// the platform answers them with pong frames automatically. The client never
/// sends JSON `ping` requests (Binance answers them with an error and closes
/// the connection with code 1008). An optional inactivity watchdog forces a
/// reconnection when no frame arrives for [inactivityTimeout].
class WebSocketStreamClient {
  /// Creates a [WebSocketStreamClient].
  ///
  /// [pingInterval] is how often the inactivity watchdog checks the
  /// connection. [inactivityTimeout] defaults to three times [pingInterval] in
  /// [WebSocketStreamMode.combined] and is disabled in
  /// [WebSocketStreamMode.raw], because user data streams can stay silent for
  /// hours.
  WebSocketStreamClient({
    required Uri baseUrl,
    required BinanceWebSocketProvider provider,
    BinanceObservabilityHooks hooks = const BinanceObservabilityHooks(),
    ReconnectionStrategy reconnectionStrategy = const ReconnectionStrategy(),
    this.pingInterval = const Duration(minutes: 3),
    this.maxBufferSize = 1000,
    this.mode = WebSocketStreamMode.combined,
    this.requestInterval = const Duration(milliseconds: 500),
    Duration? inactivityTimeout,
  }) : _baseUrl = baseUrl,
       _provider = provider,
       _hooks = hooks,
       _reconnectionStrategy = reconnectionStrategy,
       inactivityTimeout =
           inactivityTimeout ??
           (mode == WebSocketStreamMode.combined ? pingInterval * 3 : null);

  final Uri _baseUrl;
  final BinanceWebSocketProvider _provider;
  final BinanceObservabilityHooks _hooks;
  final ReconnectionStrategy _reconnectionStrategy;

  BinanceLogger get _logger => _hooks.logger;

  /// How this client addresses streams.
  final WebSocketStreamMode mode;

  /// How often the inactivity watchdog checks the connection.
  final Duration pingInterval;

  /// Maximum time without frames before forcing a reconnection, or `null` to
  /// disable the watchdog.
  final Duration? inactivityTimeout;

  /// Minimum time between live `SUBSCRIBE`/`UNSUBSCRIBE` flushes.
  ///
  /// Binance limits incoming messages per connection (10/s on Futures, 5/s on
  /// Spot); pending changes are batched into one request per flush.
  final Duration requestInterval;

  /// Maximum number of messages to buffer before emitting a lag warning.
  final int maxBufferSize;

  BinanceWebSocketChannel? _channel;
  StreamSubscription<dynamic>? _channelSubscription;
  Timer? _heartbeatTimer;
  DateTime? _lastFrameTime;

  final Map<String, StreamController<dynamic>> _controllers = {};
  final Map<String, int> _bufferCounts = {};

  /// Streams that should be active (the desired state).
  final Set<String> _activeStreams = {};

  /// Changes not yet sent to the server on the current connection.
  final Set<String> _pendingSubscribe = {};
  final Set<String> _pendingUnsubscribe = {};
  final Map<int, _LiveRequest> _inFlight = {};
  Timer? _flushTimer;
  int _nextRequestId = 1;

  int _reconnectAttempts = 0;
  bool _isClosing = false;

  final _stateController =
      StreamController<WebSocketConnectionState>.broadcast();
  WebSocketConnectionState _state = WebSocketConnectionState.disconnected;

  /// Current transport state.
  WebSocketConnectionState get connectionState => _state;

  /// Emits every transport state change: drops and reconnections included.
  ///
  /// Data streams returned by [subscribe] stay open across reconnections, so
  /// this is the only way to learn that frames may have been missed.
  Stream<WebSocketConnectionState> get connectionStates =>
      _stateController.stream;

  void _setState(WebSocketConnectionState state) {
    if (_state == state) return;
    _state = state;
    if (!_stateController.isClosed) _stateController.add(state);
  }

  Future<void>? _syncTask;
  Future<void> _synchronized(Future<void> Function() action) async {
    final previous = _syncTask;
    final completer = Completer<void>();
    _syncTask = completer.future;
    if (previous != null) {
      await previous.catchError((_) {});
    }
    try {
      await action();
    } finally {
      completer.complete();
    }
  }

  /// The streams currently requested by listeners.
  Set<String> get activeStreams => Set.unmodifiable(_activeStreams);

  /// Returns a stream for the given [streamName].
  ///
  /// The stream will automatically subscribe when the first listener is added
  /// and unsubscribe when the last listener is removed.
  Stream<dynamic> subscribe(String streamName) {
    final controller = _controllers.putIfAbsent(streamName, () {
      return StreamController<dynamic>.broadcast(
        onListen: () => unawaited(_handleSubscribe(streamName)),
        onCancel: () => unawaited(_handleUnsubscribe(streamName)),
      );
    });
    return controller.stream;
  }

  Future<void> _handleSubscribe(String streamName) async {
    await _synchronized(() async {
      if (_activeStreams.contains(streamName)) return;

      if (mode == WebSocketStreamMode.raw && _activeStreams.isNotEmpty) {
        _controllers[streamName]?.addError(
          StateError(
            'WebSocketStreamClient in raw mode supports a single active '
            'stream; cancel the current one before subscribing to another.',
          ),
        );
        return;
      }

      _activeStreams.add(streamName);

      if (_channel == null) {
        await _connect();
      } else {
        // Only combined mode can reach this point with a live channel.
        _pendingUnsubscribe.remove(streamName);
        _pendingSubscribe.add(streamName);
        _scheduleFlush();
      }
    });
  }

  Future<void> _handleUnsubscribe(String streamName) async {
    await _synchronized(() async {
      if (!_activeStreams.contains(streamName)) return;
      _activeStreams.remove(streamName);

      if (_activeStreams.isEmpty) {
        await _disconnect();
      } else if (_channel != null) {
        if (!_pendingSubscribe.remove(streamName)) {
          _pendingUnsubscribe.add(streamName);
          _scheduleFlush();
        }
      }
    });
  }

  void _scheduleFlush() {
    if (_flushTimer != null) return;
    _flushTimer = Timer(requestInterval, () {
      _flushTimer = null;
      unawaited(_synchronized(() async => _flush()));
    });
  }

  void _flush() {
    final channel = _channel;
    if (channel == null) return;

    if (_pendingUnsubscribe.isNotEmpty) {
      _sendLiveRequest(channel, 'UNSUBSCRIBE', _pendingUnsubscribe.toList());
      _pendingUnsubscribe.clear();
    }
    if (_pendingSubscribe.isNotEmpty) {
      _sendLiveRequest(channel, 'SUBSCRIBE', _pendingSubscribe.toList());
      _pendingSubscribe.clear();
    }
  }

  void _sendLiveRequest(
    BinanceWebSocketChannel channel,
    String method,
    List<String> streams,
  ) {
    final id = _nextRequestId++;
    _inFlight[id] = _LiveRequest(method, streams);
    _logger.debug('WebSocket Stream $method $streams (id $id)');
    channel.sink.add(
      jsonEncode({'method': method, 'params': streams, 'id': id}),
    );
  }

  Completer<void>? _connectionCompleter;

  Future<void> _connect() async {
    if (_isClosing || _channel != null) return;
    if (_connectionCompleter != null) return _connectionCompleter!.future;

    final completer = _connectionCompleter = Completer<void>();

    try {
      final url = _buildUrl();
      _logger.info('Connecting to WebSocket Stream: ${_redact(url)}');
      _setState(WebSocketConnectionState.connecting);
      final channel = await _provider.connect(url);

      if (_channel != null || _isClosing) {
        await channel.close();
        return;
      }

      _channel = channel;
      // The URL already carries every active stream.
      _pendingSubscribe.clear();
      _pendingUnsubscribe.clear();
      _inFlight.clear();
      _reconnectAttempts = 0;
      _lastFrameTime = DateTime.now();
      _startHeartbeat();

      _channelSubscription = channel.stream.listen(
        _onMessage,
        onError: _onError,
        onDone: _onDone,
      );
      _setState(WebSocketConnectionState.connected);
    } on Exception catch (e, st) {
      _logger.error(
        'Failed to connect to WebSocket Stream',
        error: e,
        stackTrace: st,
      );
      _scheduleReconnect();
    } finally {
      if (!completer.isCompleted) completer.complete();
      _connectionCompleter = null;
    }
  }

  /// Base path without a trailing slash (e.g. `''` or `/market`).
  String get _basePath {
    final path = _baseUrl.path;
    return path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  }

  Uri _buildUrl() {
    if (_activeStreams.isEmpty) return _baseUrl;

    return switch (mode) {
      // Binance combined streams format: <base>/stream?streams=a/b/c
      WebSocketStreamMode.combined => _baseUrl.replace(
        path: '$_basePath/stream',
        queryParameters: {'streams': _activeStreams.join('/')},
      ),
      // Binance raw stream format: <base>/ws/<stream>
      WebSocketStreamMode.raw => _baseUrl.replace(
        path: '$_basePath/ws/${_activeStreams.single}',
      ),
    };
  }

  /// Hides raw stream names (listenKeys) from logs and telemetry.
  Uri _redact(Uri url) {
    if (mode != WebSocketStreamMode.raw || _activeStreams.isEmpty) return url;
    final name = _activeStreams.single;
    final visible = name.length > 4 ? name.substring(name.length - 4) : '';
    return url.replace(path: '$_basePath/ws/***$visible');
  }

  void _onMessage(dynamic message) {
    _lastFrameTime = DateTime.now();

    try {
      final data = message is String ? jsonDecode(message) : message;

      // Response to a live SUBSCRIBE/UNSUBSCRIBE request.
      if (data is Map && data.containsKey('id') && !data.containsKey('e')) {
        _onLiveResponse(data);
        return;
      }

      switch (mode) {
        case WebSocketStreamMode.combined:
          // {"stream":"<streamName>","data":<data>}
          if (data is Map &&
              data.containsKey('stream') &&
              data.containsKey('data')) {
            _emitToController(data['stream'] as String, data['data']);
          } else {
            _logger.debug('Received unknown message format: $message');
          }
        case WebSocketStreamMode.raw:
          if (_activeStreams.isNotEmpty) {
            _emitToController(_activeStreams.single, data);
          }
      }
    } on Object catch (e, st) {
      _logger.error(
        'Error parsing WebSocket message',
        error: e,
        stackTrace: st,
      );
    }
  }

  void _onLiveResponse(Map<dynamic, dynamic> data) {
    final id = data['id'];
    final request = id is int ? _inFlight.remove(id) : null;
    final error = data['error'];
    if (error == null) return;

    _logger.error(
      'WebSocket Stream ${request?.method ?? 'request'} rejected: $error',
    );
    if (request == null || request.method != 'SUBSCRIBE') return;

    for (final stream in request.streams) {
      _activeStreams.remove(stream);
      final controller = _controllers[stream];
      if (controller != null && !controller.isClosed) {
        controller.addError(
          StateError('Binance rejected SUBSCRIBE for "$stream": $error'),
        );
      }
    }
  }

  void _emitToController(String streamName, dynamic data) {
    final controller = _controllers[streamName];
    if (controller != null && !controller.isClosed) {
      if (controller.hasListener) {
        final count = (_bufferCounts[streamName] ?? 0) + 1;
        _bufferCounts[streamName] = count;

        if (count > maxBufferSize) {
          _hooks.onStreamLag?.call(
            StreamLagWarning(
              streamName: streamName,
              bufferSize: count,
              maxBufferSize: maxBufferSize,
            ),
          );
        }

        controller.add(data);

        scheduleMicrotask(() {
          _bufferCounts[streamName] = (_bufferCounts[streamName] ?? 1) - 1;
        });
      }
    }
  }

  void _onError(Object error, StackTrace stackTrace) {
    _logger.error(
      'WebSocket Stream error',
      error: error,
      stackTrace: stackTrace,
    );
    _scheduleReconnect();
  }

  void _onDone() {
    _logger.info('WebSocket Stream connection closed');
    if (!_isClosing) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_isClosing) return;
    _stopHeartbeat();
    _flushTimer?.cancel();
    _flushTimer = null;
    unawaited(_channelSubscription?.cancel());
    _channelSubscription = null;
    _channel = null;
    _setState(WebSocketConnectionState.disconnected);

    if (_activeStreams.isEmpty) return;

    final delay = _reconnectionStrategy.getDelay(_reconnectAttempts++);
    _logger.info('Reconnecting in ${delay.inSeconds}s...');

    _hooks.telemetry.report(
      WebSocketReconnecting(
        timestamp: DateTime.now(),
        url: _redact(_buildUrl()),
        attempt: _reconnectAttempts,
      ),
    );

    Timer(delay, () => unawaited(_connect()));
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    final timeout = inactivityTimeout;
    if (timeout == null) return;

    _heartbeatTimer = Timer.periodic(pingInterval, (timer) {
      final lastFrame = _lastFrameTime;
      if (lastFrame != null && DateTime.now().difference(lastFrame) > timeout) {
        _logger.warning('WebSocket inactivity timeout, forcing reconnection');
        unawaited(_channel?.close());
        _scheduleReconnect();
      }
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  Future<void> _disconnect() async {
    _stopHeartbeat();
    _flushTimer?.cancel();
    _flushTimer = null;
    _pendingSubscribe.clear();
    _pendingUnsubscribe.clear();
    _inFlight.clear();
    await _channelSubscription?.cancel();
    _channelSubscription = null;
    await _channel?.close();
    _channel = null;
    _setState(WebSocketConnectionState.disconnected);
  }

  /// Closes the client and all active streams.
  Future<void> close() async {
    _isClosing = true;
    for (final controller in _controllers.values) {
      await controller.close();
    }
    _controllers.clear();
    _activeStreams.clear();
    await _disconnect();
    await _stateController.close();
  }
}

final class _LiveRequest {
  const _LiveRequest(this.method, this.streams);

  final String method;
  final List<String> streams;
}
