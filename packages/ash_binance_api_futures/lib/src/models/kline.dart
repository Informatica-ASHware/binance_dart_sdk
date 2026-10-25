import 'package:ash_binance_api_core/ash_binance_api_core.dart';
import 'package:meta/meta.dart';

/// A USDⓈ-M Futures candlestick, from the REST `GET /fapi/v1/klines`
/// endpoint or the `<symbol>@kline_<interval>` WebSocket stream.
///
/// Times are UTC. Prices and volumes are [Decimal]; use [Decimal.toDouble]
/// for indicator math.
@immutable
final class FuturesKline {
  /// Creates a [FuturesKline].
  const FuturesKline({
    required this.symbol,
    required this.interval,
    required this.openTime,
    required this.closeTime,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    required this.volume,
    required this.quoteVolume,
    required this.numberOfTrades,
    required this.takerBuyBaseVolume,
    required this.takerBuyQuoteVolume,
    required this.isClosed,
    this.firstTradeId,
    this.lastTradeId,
  });

  /// Parses the `k` object of a WebSocket kline event.
  factory FuturesKline.fromWs(Map<String, dynamic> k) => FuturesKline(
    symbol: Symbol(k['s'] as String),
    interval: parseInterval(k['i'] as String),
    openTime: _utc(k['t']),
    closeTime: _utc(k['T']),
    open: Decimal.parse(k['o'] as String),
    high: Decimal.parse(k['h'] as String),
    low: Decimal.parse(k['l'] as String),
    close: Decimal.parse(k['c'] as String),
    volume: Decimal.parse(k['v'] as String),
    quoteVolume: Decimal.parse(k['q'] as String),
    numberOfTrades: (k['n'] as num).toInt(),
    takerBuyBaseVolume: Decimal.parse(k['V'] as String),
    takerBuyQuoteVolume: Decimal.parse(k['Q'] as String),
    isClosed: k['x'] as bool,
    firstTradeId: (k['f'] as num?)?.toInt(),
    lastTradeId: (k['L'] as num?)?.toInt(),
  );

  /// Parses one row of `GET /fapi/v1/klines`.
  ///
  /// The REST row carries no symbol, interval or closed flag: [symbol] and
  /// [interval] come from the request, and the candle counts as closed when
  /// its close time is before [now] (defaults to the current time), so the
  /// last, still-forming candle reports `isClosed == false`.
  factory FuturesKline.fromRest(
    List<dynamic> row, {
    required Symbol symbol,
    required Interval interval,
    DateTime? now,
  }) {
    final closeTime = _utc(row[6]);
    return FuturesKline(
      symbol: symbol,
      interval: interval,
      openTime: _utc(row[0]),
      closeTime: closeTime,
      open: Decimal.parse(row[1] as String),
      high: Decimal.parse(row[2] as String),
      low: Decimal.parse(row[3] as String),
      close: Decimal.parse(row[4] as String),
      volume: Decimal.parse(row[5] as String),
      quoteVolume: Decimal.parse(row[7] as String),
      numberOfTrades: (row[8] as num).toInt(),
      takerBuyBaseVolume: Decimal.parse(row[9] as String),
      takerBuyQuoteVolume: Decimal.parse(row[10] as String),
      isClosed: closeTime.isBefore((now ?? DateTime.now()).toUtc()),
    );
  }

  /// Trading pair.
  final Symbol symbol;

  /// Candle interval.
  final Interval interval;

  /// Start of the candle (UTC).
  final DateTime openTime;

  /// End of the candle (UTC), inclusive.
  final DateTime closeTime;

  /// Opening price.
  final Decimal open;

  /// Highest price.
  final Decimal high;

  /// Lowest price.
  final Decimal low;

  /// Closing price (last price while the candle is still open).
  final Decimal close;

  /// Base asset volume.
  final Decimal volume;

  /// Quote asset volume.
  final Decimal quoteVolume;

  /// Number of trades.
  final int numberOfTrades;

  /// Taker buy base asset volume.
  final Decimal takerBuyBaseVolume;

  /// Taker buy quote asset volume.
  final Decimal takerBuyQuoteVolume;

  /// Whether the candle is final. While `false`, later updates for the same
  /// [openTime] replace this one.
  final bool isClosed;

  /// First trade id (WebSocket only).
  final int? firstTradeId;

  /// Last trade id (WebSocket only).
  final int? lastTradeId;

  /// Resolves Binance's interval string (`1m`, `4h`, `1M`...) to [Interval].
  static Interval parseInterval(String value) => Interval.values.firstWhere(
    (interval) => interval.value == value,
    orElse: () => throw FormatException('Unknown interval: $value'),
  );

  static DateTime _utc(Object? millis) => DateTime.fromMillisecondsSinceEpoch(
    (millis! as num).toInt(),
    isUtc: true,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FuturesKline &&
          symbol == other.symbol &&
          interval == other.interval &&
          openTime == other.openTime &&
          closeTime == other.closeTime &&
          open == other.open &&
          high == other.high &&
          low == other.low &&
          close == other.close &&
          volume == other.volume &&
          isClosed == other.isClosed;

  @override
  int get hashCode =>
      Object.hash(symbol, interval, openTime, close, volume, isClosed);

  @override
  String toString() =>
      'FuturesKline(${symbol.value} ${interval.value} '
      '${openTime.toIso8601String()} o:$open h:$high l:$low c:$close '
      'v:$volume${isClosed ? '' : ' open'})';
}

/// A `<symbol>@kline_<interval>` WebSocket event.
@immutable
final class FuturesKlineEvent {
  /// Creates a [FuturesKlineEvent].
  const FuturesKlineEvent({
    required this.eventTime,
    required this.symbol,
    required this.kline,
  });

  /// Parses the event payload (the `data` of a combined stream frame).
  factory FuturesKlineEvent.fromJson(Map<String, dynamic> json) =>
      FuturesKlineEvent(
        eventTime: DateTime.fromMillisecondsSinceEpoch(
          (json['E'] as num).toInt(),
          isUtc: true,
        ),
        symbol: Symbol(json['s'] as String),
        kline: FuturesKline.fromWs(Map<String, dynamic>.from(json['k'] as Map)),
      );

  /// When Binance produced the event (UTC).
  final DateTime eventTime;

  /// Trading pair.
  final Symbol symbol;

  /// Current state of the candle.
  final FuturesKline kline;

  @override
  String toString() =>
      'FuturesKlineEvent(${eventTime.toIso8601String()}, $kline)';
}
