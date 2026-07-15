import 'package:ash_binance_api_core/ash_binance_api_core.dart';
import 'package:ash_binance_api_futures/src/enums.dart';
import 'package:meta/meta.dart';

/// Represents a position in Binance Futures.
///
/// Produced from `GET /fapi/v2/positionRisk`. That endpoint does **not** report
/// the margin breakdown, so [initialMargin], [maintMargin],
/// [positionInitialMargin] and [openOrderInitialMargin] are `null` for its
/// payloads. They are populated only when the payload comes from a source that
/// does report them (e.g. the `positions` array of `GET /fapi/v2/account`).
/// A `null` there means "not reported by this endpoint", which is deliberately
/// distinct from a reported zero.
@immutable
final class FuturesPosition {
  /// Creates a [FuturesPosition].
  const FuturesPosition({
    required this.symbol,
    required this.unrealizedProfit,
    required this.leverage,
    required this.isolated,
    required this.entryPrice,
    required this.markPrice,
    required this.liquidationPrice,
    required this.maxNotional,
    required this.positionSide,
    required this.positionAmt,
    required this.notional,
    required this.isolatedWallet,
    required this.updateTime,
    required this.marginType,
    required this.isolatedMargin,
    this.initialMargin,
    this.maintMargin,
    this.positionInitialMargin,
    this.openOrderInitialMargin,
    this.breakEvenPrice,
    this.isAutoAddMargin,
    this.bidNotional,
    this.askNotional,
    this.adlQuantile,
  });

  /// Creates a [FuturesPosition] from a JSON map.
  ///
  /// Tolerates the spelling differences between Binance payloads: position risk
  /// reports `unRealizedProfit` (capital `R`) while account payloads report
  /// `unrealizedProfit`, and position risk describes isolation through
  /// `marginType` instead of an explicit `isolated` flag.
  ///
  /// Throws a [FormatException] naming the offending field when a value the
  /// endpoint is contractually required to send is absent.
  factory FuturesPosition.fromJson(Map<String, dynamic> json) {
    final marginType = _marginType(json['marginType']);
    return FuturesPosition(
      symbol: Symbol(_string(json, 'symbol')),
      unrealizedProfit: _decimal(json, 'unRealizedProfit', 'unrealizedProfit'),
      leverage: int.parse(_string(json, 'leverage')),
      isolated: _isolated(json, marginType),
      entryPrice: _decimal(json, 'entryPrice'),
      markPrice: _decimal(json, 'markPrice'),
      liquidationPrice: _decimal(json, 'liquidationPrice'),
      maxNotional: _maxNotional(json),
      positionSide: PositionSide.values.firstWhere(
        (e) => e.value == json['positionSide'],
        orElse: () => PositionSide.both,
      ),
      positionAmt: _decimal(json, 'positionAmt'),
      notional: _decimal(json, 'notional'),
      isolatedWallet: _decimal(json, 'isolatedWallet'),
      updateTime: DateTime.fromMillisecondsSinceEpoch(_int(json, 'updateTime')),
      marginType: marginType,
      isolatedMargin: _decimal(json, 'isolatedMargin'),
      // Not reported by `/fapi/v2/positionRisk`: null, never a fabricated zero.
      initialMargin: _decimalOrNull(json, 'initialMargin'),
      maintMargin: _decimalOrNull(json, 'maintMargin'),
      positionInitialMargin: _decimalOrNull(json, 'positionInitialMargin'),
      openOrderInitialMargin: _decimalOrNull(json, 'openOrderInitialMargin'),
      breakEvenPrice: _decimalOrNull(json, 'breakEvenPrice'),
      isAutoAddMargin: _boolOrNull(json['isAutoAddMargin']),
      bidNotional: _decimalOrNull(json, 'bidNotional'),
      askNotional: _decimalOrNull(json, 'askNotional'),
      adlQuantile: _intOrNull(json, 'adlQuantile') ?? _intOrNull(json, 'adl'),
    );
  }

  /// The symbol of the position.
  final Symbol symbol;

  /// Initial margin required, or `null` when the endpoint does not report it.
  final Decimal? initialMargin;

  /// Maintenance margin required, or `null` when not reported.
  final Decimal? maintMargin;

  /// Unrealized profit.
  final Decimal unrealizedProfit;

  /// Initial margin of the position, or `null` when not reported.
  final Decimal? positionInitialMargin;

  /// Initial margin of open orders, or `null` when not reported.
  final Decimal? openOrderInitialMargin;

  /// Current leverage.
  final int leverage;

  /// Whether the position is isolated.
  final bool isolated;

  /// Average entry price.
  final Decimal entryPrice;

  /// Current mark price.
  final Decimal markPrice;

  /// Liquidation price.
  final Decimal liquidationPrice;

  /// Maximum notional value at current leverage.
  final Decimal maxNotional;

  /// Position side.
  final PositionSide positionSide;

  /// Position amount.
  final Decimal positionAmt;

  /// Notional value.
  final Decimal notional;

  /// Isolated wallet balance.
  final Decimal isolatedWallet;

  /// Last update time.
  final DateTime updateTime;

  /// Margin type.
  final MarginType marginType;

  /// Isolated margin.
  final Decimal isolatedMargin;

  /// Break-even price, or `null` when not reported.
  final Decimal? breakEvenPrice;

  /// Whether margin is added automatically, or `null` when not reported.
  final bool? isAutoAddMargin;

  /// Bid notional.
  final Decimal? bidNotional;

  /// Ask notional.
  final Decimal? askNotional;

  /// ADL quantile.
  final int? adlQuantile;

  static Object? _raw(Map<String, dynamic> json, String key, [String? alt]) {
    final value = json[key];
    if (value != null) return value;
    return alt == null ? null : json[alt];
  }

  static String _string(Map<String, dynamic> json, String key, [String? alt]) {
    final value = _raw(json, key, alt);
    if (value == null) throw _missing(key, json);
    return value.toString();
  }

  static Decimal _decimal(
    Map<String, dynamic> json,
    String key, [
    String? alt,
  ]) {
    final value = _raw(json, key, alt);
    if (value == null) throw _missing(key, json);
    return Decimal.parse(value.toString());
  }

  static Decimal? _decimalOrNull(
    Map<String, dynamic> json,
    String key, [
    String? alt,
  ]) {
    final value = _raw(json, key, alt);
    return value == null ? null : Decimal.parse(value.toString());
  }

  /// Position risk sends `maxNotionalValue`; account payloads send
  /// `maxNotional`. Absent in both, the notional cap is reported as zero.
  static Decimal _maxNotional(Map<String, dynamic> json) {
    return _decimalOrNull(json, 'maxNotionalValue', 'maxNotional') ??
        Decimal.zero;
  }

  /// Position risk has no `isolated` flag; it describes isolation through
  /// `marginType`. Derive the flag when the payload omits it.
  static bool _isolated(Map<String, dynamic> json, MarginType marginType) {
    return _boolOrNull(json['isolated']) ?? (marginType == MarginType.isolated);
  }

  static int _int(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) throw _missing(key, json);
    return value is int ? value : int.parse(value.toString());
  }

  static int? _intOrNull(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    return value is int ? value : int.tryParse(value.toString());
  }

  /// Reads a boolean that Binance may send as a bool or as `"true"`/`"false"`.
  static bool? _boolOrNull(Object? value) {
    if (value == null) return null;
    if (value is bool) return value;
    return switch (value.toString().toLowerCase()) {
      'true' => true,
      'false' => false,
      _ => null,
    };
  }

  /// Maps Binance's margin type spellings onto [MarginType].
  ///
  /// Position risk reports `"isolated"`/`"cross"` while the trading endpoints
  /// use `"ISOLATED"`/`"CROSSED"`; both spellings are accepted, and anything
  /// unrecognized falls back to cross margin.
  static MarginType _marginType(Object? value) {
    return switch (value?.toString().toUpperCase()) {
      'ISOLATED' => MarginType.isolated,
      'CROSS' || 'CROSSED' => MarginType.cross,
      _ => MarginType.cross,
    };
  }

  static FormatException _missing(String key, Map<String, dynamic> json) {
    // Report the payload's keys, never its values: positions carry balances.
    return FormatException(
      'FuturesPosition.fromJson: missing required field "$key" '
      '(payload keys: ${json.keys.join(', ')})',
    );
  }
}
