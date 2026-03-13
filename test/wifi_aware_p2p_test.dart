import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_aware_p2p/wifi_aware_p2p.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel methodChannel = MethodChannel('wifi_aware_p2p/methods');

  late List<MethodCall> log;

  setUp(() {
    log = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      log.add(call);
      switch (call.method) {
        case 'isSupported':
          return true;
        case 'isAvailable':
          return true;
        case 'startSession':
          return null;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
  });

  group('WifiAwareP2P.isSupported()', () {
    test('returns true when native returns true', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        log.add(call);
        if (call.method == 'isSupported') return true;
        return null;
      });

      final result = await WifiAwareP2P.isSupported();
      expect(result, isTrue);
      expect(log.last.method, 'isSupported');
    });

    test('returns false when native returns false', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        if (call.method == 'isSupported') return false;
        return null;
      });

      final result = await WifiAwareP2P.isSupported();
      expect(result, isFalse);
    });

    test('returns false when PlatformException is thrown', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        if (call.method == 'isSupported') {
          throw PlatformException(code: 'ERROR', message: 'test');
        }
        return null;
      });

      final result = await WifiAwareP2P.isSupported();
      expect(result, isFalse);
    });
  });

  group('WifiAwareP2P.isAvailable()', () {
    test('returns true when native returns true', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        if (call.method == 'isAvailable') return true;
        return null;
      });

      final result = await WifiAwareP2P.isAvailable();
      expect(result, isTrue);
    });

    test('returns false when native returns false', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        if (call.method == 'isAvailable') return false;
        return null;
      });

      final result = await WifiAwareP2P.isAvailable();
      expect(result, isFalse);
    });

    test('returns false when PlatformException is thrown', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        if (call.method == 'isAvailable') {
          throw PlatformException(code: 'ERROR', message: 'test');
        }
        return null;
      });

      final result = await WifiAwareP2P.isAvailable();
      expect(result, isFalse);
    });
  });

  group('WifiAwareP2P.startSession()', () {
    test('calls startSession on the native method channel', () async {
      await WifiAwareP2P.startSession();
      expect(log.any((c) => c.method == 'startSession'), isTrue);
    });

    test('returns a WifiAwareSession on success', () async {
      final session = await WifiAwareP2P.startSession();
      expect(session, isA<WifiAwareSession>());
      expect(session.isClosed, isFalse);
      await session.close();
    });
  });

  group('Exception mapping from PlatformException codes', () {
    test('NOT_SUPPORTED maps to WifiAwareNotSupportedException', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        if (call.method == 'startSession') {
          throw PlatformException(
              code: 'NOT_SUPPORTED', message: 'Not supported',);
        }
        return null;
      });

      expect(
        () => WifiAwareP2P.startSession(),
        throwsA(isA<WifiAwareNotSupportedException>()),
      );
    });

    test('NOT_AVAILABLE maps to WifiAwareNotAvailableException', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        if (call.method == 'startSession') {
          throw PlatformException(
              code: 'NOT_AVAILABLE', message: 'Not available',);
        }
        return null;
      });

      expect(
        () => WifiAwareP2P.startSession(),
        throwsA(isA<WifiAwareNotAvailableException>()),
      );
    });

    test('SESSION_ERROR maps to WifiAwareSessionException', () {
      final exception =
          WifiAwareException.fromCode('SESSION_ERROR', 'Session error');
      expect(exception, isA<WifiAwareSessionException>());
      expect(exception.message, 'Session error');
    });

    test('CONNECTION_ERROR maps to WifiAwareConnectionException', () {
      final exception =
          WifiAwareException.fromCode('CONNECTION_ERROR', 'Conn error');
      expect(exception, isA<WifiAwareConnectionException>());
    });

    test('TRANSFER_ERROR maps to WifiAwareTransferException', () {
      final exception =
          WifiAwareException.fromCode('TRANSFER_ERROR', 'Transfer error');
      expect(exception, isA<WifiAwareTransferException>());
    });

    test('unknown code maps to base WifiAwareException', () {
      final exception =
          WifiAwareException.fromCode('UNKNOWN', 'Unknown error');
      expect(exception, isA<WifiAwareException>());
      expect(exception.runtimeType, WifiAwareException);
      expect(exception.code, 'UNKNOWN');
    });
  });
}
