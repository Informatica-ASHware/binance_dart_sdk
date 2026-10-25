import 'package:ash_binance_api_core/ash_binance_api_core.dart';
import 'package:test/test.dart';

void main() {
  group('Interval', () {
    test('values are correct', () {
      expect(Interval.s1.value, '1s');
      expect(Interval.m1.value, '1m');
      expect(Interval.h1.value, '1h');
      expect(Interval.d1.value, '1d');
      expect(Interval.mo1.value, '1M');
    });

    test('toString returns value', () {
      expect(Interval.m15.toString(), '15m');
    });
  });

  group('BinanceEnvironment', () {
    test('mainnet urls', () {
      expect(BinanceEnvironment.mainnet.spotBaseUrl, 'https://api.binance.com');
      expect(
        BinanceEnvironment.mainnet.futuresBaseUrl,
        'https://fapi.binance.com',
      );
    });

    test('spotTestnet urls', () {
      expect(
        BinanceEnvironment.spotTestnet.spotBaseUrl,
        'https://testnet.binance.vision',
      );
      expect(BinanceEnvironment.spotTestnet.futuresBaseUrl, isEmpty);
      expect(
        BinanceEnvironment.spotTestnet.spotStreamBaseUrl,
        'wss://stream.testnet.binance.vision',
      );
      expect(
        BinanceEnvironment.spotTestnet.spotWsApiBaseUrl,
        'wss://ws-api.testnet.binance.vision/ws-api/v3',
      );
    });

    test('demo urls (demo.binance.com)', () {
      const env = BinanceEnvironment.demo;
      expect(env.spotBaseUrl, 'https://demo-api.binance.com');
      expect(env.futuresBaseUrl, 'https://demo-fapi.binance.com');
      expect(env.spotStreamBaseUrl, 'wss://demo-stream.binance.com');
      expect(env.spotWsApiBaseUrl, 'wss://demo-ws-api.binance.com/ws-api/v3');
      expect(
        env.futuresMarketStreamBaseUrl,
        'wss://demo-fstream.binance.com/market',
      );
      expect(
        env.futuresPrivateStreamBaseUrl,
        'wss://demo-fstream.binance.com/private',
      );
    });

    test('futuresTestnet urls', () {
      expect(BinanceEnvironment.futuresTestnet.spotBaseUrl, isEmpty);
      expect(
        BinanceEnvironment.futuresTestnet.futuresBaseUrl,
        'https://testnet.binancefuture.com',
      );
    });
  });
}
