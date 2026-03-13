
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_aware_p2p/wifi_aware_p2p.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel methodChannel = MethodChannel('wifi_aware_p2p/methods');

  late List<MethodCall> log;
  late WifiAwareSession session;

  setUp(() async {
    log = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      log.add(call);
      return null;
    });

    session = await WifiAwareP2P.startSession();
  });

  tearDown(() async {
    await session.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
  });

  group('publish()', () {
    test('sends correct arguments with default type', () async {
      await session.publish(serviceName: 'com.example.test');

      final call = log.firstWhere((c) => c.method == 'publish');
      expect(call.arguments['serviceName'], 'com.example.test');
      expect(call.arguments['type'], 'unsolicited');
      expect(call.arguments['serviceInfo'], isNull);
    });

    test('sends correct arguments with serviceInfo and type', () async {
      await session.publish(
        serviceName: 'com.example.chat',
        type: PublishType.solicited,
        serviceInfo: {'role': 'host', 'version': '1'},
      );

      final call = log.firstWhere((c) => c.method == 'publish');
      expect(call.arguments['serviceName'], 'com.example.chat');
      expect(call.arguments['type'], 'solicited');
      expect(call.arguments['serviceInfo'], {'role': 'host', 'version': '1'});
    });
  });

  group('subscribe()', () {
    test('sends correct arguments with default type', () async {
      await session.subscribe(serviceName: 'com.example.test');

      final call = log.firstWhere((c) => c.method == 'subscribe');
      expect(call.arguments['serviceName'], 'com.example.test');
      expect(call.arguments['type'], 'passive');
    });

    test('sends correct arguments with active type', () async {
      await session.subscribe(
        serviceName: 'com.example.find',
        type: SubscribeType.active,
      );

      final call = log.firstWhere((c) => c.method == 'subscribe');
      expect(call.arguments['serviceName'], 'com.example.find');
      expect(call.arguments['type'], 'active');
    });
  });

  group('sendMessage()', () {
    test('sends correct arguments for valid message', () async {
      final data = Uint8List.fromList([1, 2, 3, 4, 5]);
      await session.sendMessage('peer_123', data);

      final call = log.firstWhere((c) => c.method == 'sendMessage');
      expect(call.arguments['peerId'], 'peer_123');
      expect(call.arguments['data'], data);
    });

    test('throws WifiAwareSessionException when data exceeds 255 bytes',
        () async {
      final data = Uint8List(256);
      expect(
        () => session.sendMessage('peer_123', data),
        throwsA(isA<WifiAwareSessionException>()),
      );
    });

    test('allows exactly 255 bytes', () async {
      final data = Uint8List(255);
      await session.sendMessage('peer_255', data);

      final call = log.firstWhere((c) => c.method == 'sendMessage');
      expect(call.arguments['peerId'], 'peer_255');
    });

    test('throws when message is 300 bytes', () async {
      final data = Uint8List(300);
      expect(
        () => session.sendMessage('peer_123', data),
        throwsA(
          isA<WifiAwareSessionException>().having(
            (e) => e.message,
            'message',
            contains('255 bytes'),
          ),
        ),
      );
    });
  });

  group('close()', () {
    test('calls closeSession on native channel', () async {
      // Create a separate session for this test so we don't interfere
      // with tearDown.
      final localSession = await WifiAwareP2P.startSession();
      log.clear();

      await localSession.close();

      expect(log.any((c) => c.method == 'closeSession'), isTrue);
    });

    test('marks session as closed', () async {
      final localSession = await WifiAwareP2P.startSession();
      expect(localSession.isClosed, isFalse);

      await localSession.close();
      expect(localSession.isClosed, isTrue);
    });

    test('throws when calling publish on closed session', () async {
      final localSession = await WifiAwareP2P.startSession();
      await localSession.close();

      expect(
        () => localSession.publish(serviceName: 'com.example.test'),
        throwsA(isA<WifiAwareSessionException>()),
      );
    });

    test('close is idempotent', () async {
      final localSession = await WifiAwareP2P.startSession();
      await localSession.close();
      log.clear();

      // Second close should not throw and should not call native
      await localSession.close();
      expect(log.where((c) => c.method == 'closeSession'), isEmpty);
    });
  });

  group('DiscoveredPeer.fromMap()', () {
    test('parses all fields correctly', () {
      final map = <String, dynamic>{
        'type': 'discovered',
        'peerId': 'peer_abc',
        'serviceName': 'com.example.test',
        'serviceInfo': <String, dynamic>{'key': 'value'},
        'distanceMm': 1500,
        'discoveredAt': 1700000000000,
      };

      final peer = DiscoveredPeer.fromMap(map);
      expect(peer.peerId, 'peer_abc');
      expect(peer.serviceName, 'com.example.test');
      expect(peer.serviceInfo, {'key': 'value'});
      expect(peer.distanceMm, 1500);
      expect(
          peer.discoveredAt,
          DateTime.fromMillisecondsSinceEpoch(1700000000000),);
    });

    test('parses with null optional fields', () {
      final map = <String, dynamic>{
        'type': 'discovered',
        'peerId': 'peer_xyz',
        'serviceName': 'com.example.other',
        'serviceInfo': null,
        'distanceMm': null,
        'discoveredAt': null,
      };

      final peer = DiscoveredPeer.fromMap(map);
      expect(peer.peerId, 'peer_xyz');
      expect(peer.serviceName, 'com.example.other');
      expect(peer.serviceInfo, isNull);
      expect(peer.distanceMm, isNull);
      // discoveredAt defaults to DateTime.now() when null
      expect(peer.discoveredAt, isA<DateTime>());
    });

    test('equality is based on peerId', () {
      final peer1 = DiscoveredPeer.fromMap(<String, dynamic>{
        'peerId': 'same_id',
        'serviceName': 'svc1',
      });
      final peer2 = DiscoveredPeer.fromMap(<String, dynamic>{
        'peerId': 'same_id',
        'serviceName': 'svc2',
      });
      final peer3 = DiscoveredPeer.fromMap(<String, dynamic>{
        'peerId': 'different_id',
        'serviceName': 'svc1',
      });

      expect(peer1, equals(peer2));
      expect(peer1, isNot(equals(peer3)));
      expect(peer1.hashCode, peer2.hashCode);
    });

    test('toMap round-trips correctly', () {
      final original = DiscoveredPeer(
        peerId: 'p1',
        serviceName: 'com.example.test',
        serviceInfo: {'a': 'b'},
        distanceMm: 2000,
        discoveredAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      );

      final map = original.toMap();
      expect(map['peerId'], 'p1');
      expect(map['serviceName'], 'com.example.test');
      expect(map['serviceInfo'], {'a': 'b'});
      expect(map['distanceMm'], 2000);
      expect(map['discoveredAt'], 1700000000000);
    });
  });

  group('PeerMessage.fromMap()', () {
    test('parses all fields correctly', () {
      final data = Uint8List.fromList([72, 101, 108, 108, 111]); // "Hello"
      final map = <String, dynamic>{
        'peerId': 'msg_peer',
        'data': data,
        'receivedAt': 1700000000000,
      };

      final message = PeerMessage.fromMap(map);
      expect(message.peerId, 'msg_peer');
      expect(message.data, data);
      expect(
          message.receivedAt,
          DateTime.fromMillisecondsSinceEpoch(1700000000000),);
    });

    test('defaults receivedAt to now when null', () {
      final data = Uint8List.fromList([1, 2, 3]);
      final before = DateTime.now();
      final message = PeerMessage.fromMap(<String, dynamic>{
        'peerId': 'p',
        'data': data,
        'receivedAt': null,
      });
      final after = DateTime.now();

      expect(message.receivedAt.isAfter(before) ||
          message.receivedAt.isAtSameMomentAs(before), isTrue,);
      expect(message.receivedAt.isBefore(after) ||
          message.receivedAt.isAtSameMomentAs(after), isTrue,);
    });

    test('toString includes peerId and byte count', () {
      final message = PeerMessage(
        peerId: 'peer1',
        data: Uint8List(10),
        receivedAt: DateTime.now(),
      );
      expect(message.toString(), contains('peer1'));
      expect(message.toString(), contains('10 bytes'));
    });
  });

  group('TransferProgress', () {
    test('fromMap parses correctly', () {
      final map = <String, dynamic>{
        'peerId': 'tp_peer',
        'bytesTransferred': 5000,
        'totalBytes': 10000,
      };

      final progress = TransferProgress.fromMap(map);
      expect(progress.peerId, 'tp_peer');
      expect(progress.bytesTransferred, 5000);
      expect(progress.totalBytes, 10000);
    });

    test('progress returns correct fraction', () {
      const progress = TransferProgress(
        peerId: 'p',
        bytesTransferred: 250,
        totalBytes: 1000,
      );
      expect(progress.progress, 0.25);
    });

    test('progress returns 0.0 when totalBytes is 0', () {
      const progress = TransferProgress(
        peerId: 'p',
        bytesTransferred: 0,
        totalBytes: 0,
      );
      expect(progress.progress, 0.0);
    });

    test('progress returns 1.0 when fully transferred', () {
      const progress = TransferProgress(
        peerId: 'p',
        bytesTransferred: 500,
        totalBytes: 500,
      );
      expect(progress.progress, 1.0);
    });

    test('toString includes percentage', () {
      const progress = TransferProgress(
        peerId: 'peer_x',
        bytesTransferred: 750,
        totalBytes: 1000,
      );
      final str = progress.toString();
      expect(str, contains('peer_x'));
      expect(str, contains('750'));
      expect(str, contains('1000'));
      expect(str, contains('75.0%'));
    });
  });
}
