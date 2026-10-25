// Verifies the USDⓈ-M Futures user data stream end to end:
// signed REST call, listenKey lifecycle and the /private WebSocket route.
//
// Keys come from the environment so they never end up in shell history or
// source code:
//
//   export BINANCE_API_KEY=...
//   export BINANCE_API_SECRET=...
//   dart run bin/user_data_check.dart --demo --seconds 120
//
// --demo uses Binance Demo Trading (demo-fapi / demo-fstream, keys created on
// demo.binance.com); --testnet uses testnet.binancefuture.com, the same
// exchange under its older hosts. Without either flag it uses mainnet.
//
// While it runs, change the leverage of BTCUSDT (ACCOUNT_CONFIG_UPDATE) or
// place and cancel a limit order (ORDER_TRADE_UPDATE) in the demo web UI.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ash_binance_api_core/ash_binance_api_core.dart';
import 'package:ash_binance_api_futures/ash_binance_api_futures.dart';

Future<void> main(List<String> args) async {
  final environment = args.contains('--demo')
      ? BinanceEnvironment.demo
      : args.contains('--testnet')
      ? BinanceEnvironment.futuresTestnet
      : BinanceEnvironment.mainnet;
  final secondsIndex = args.indexOf('--seconds');
  final seconds = secondsIndex >= 0 && secondsIndex + 1 < args.length
      ? int.tryParse(args[secondsIndex + 1]) ?? 90
      : 90;

  final apiKey = Platform.environment['BINANCE_API_KEY'];
  final apiSecret = Platform.environment['BINANCE_API_SECRET'];
  if (apiKey == null || apiSecret == null) {
    stderr.writeln(
      'Set BINANCE_API_KEY and BINANCE_API_SECRET (HMAC) and run:\n'
      '  dart run bin/user_data_check.dart [--demo | --testnet] [--seconds N]',
    );
    exitCode = 64;
    return;
  }

  final secret = SecureByteBuffer(Uint8List.fromList(utf8.encode(apiSecret)));
  final credentials = HmacCredentials(apiKey: apiKey, apiSecret: secret);
  final httpClient = DefaultBinanceHttpClient(
    environment: environment,
    credentials: credentials,
    signer: HmacRequestSigner(credentials),
  );

  print('Environment: ${environment.name}');

  final balances = await BinanceFuturesAccountRest(httpClient).getBalances();
  final signedOk = balances.fold(
    onSuccess: (list) {
      print('Signed REST OK: ${list.length} balance entries');
      return true;
    },
    onFailure: (error) {
      print('Signed REST FAILED: $error');
      return false;
    },
  );
  if (!signedOk) {
    secret.dispose();
    exitCode = 1;
    return;
  }

  final feed = createFuturesUserDataFeed(
    environment: environment,
    httpClient: httpClient,
  );

  final statusSub = feed.status.listen((status) {
    final detail = switch (status) {
      UserDataFeedAuthFailed(:final reason) => ' ($reason)',
      UserDataFeedReconnectedAfterGap(:final gap) => ' (gap $gap)',
      _ => '',
    };
    print('${_now()} status: ${status.runtimeType}$detail');
  });

  var events = 0;
  final eventsSub = feed.events.listen((event) {
    events++;
    final detail = switch (event) {
      OrderTradeUpdate(
        :final symbol,
        :final side,
        :final orderType,
        :final status,
      ) =>
        '${symbol.value} $side $orderType $status',
      AccountUpdate(:final reason, :final balances, :final positions) =>
        '$reason: ${balances.length} balances, ${positions.length} positions',
      AccountConfigUpdate(:final symbol, :final leverage) =>
        '${symbol?.value} leverage $leverage',
      RawUserDataEvent(:final type, :final parseError) =>
        '$type${parseError == null ? ' (not modelled)' : ' (parse error: $parseError)'}',
      _ => '',
    };
    print('${_now()} event: ${event.runtimeType} $detail');
  });

  await feed.start();
  print('Listening on the /private route for $seconds s...');
  await Future<void>.delayed(Duration(seconds: seconds));

  await feed.stop();
  await statusSub.cancel();
  await eventsSub.cancel();
  secret.dispose();
  print('Done: $events events received.');
}

String _now() => DateTime.now().toIso8601String().substring(11, 19);
