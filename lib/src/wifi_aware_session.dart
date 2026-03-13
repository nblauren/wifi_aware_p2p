import 'dart:async';
import 'package:flutter/services.dart';

import 'data_connection.dart';
import 'enums.dart';
import 'exceptions.dart';
import 'models/discovered_peer.dart';
import 'models/peer_message.dart';

/// Represents an active Wi-Fi Aware session.
///
/// A session is required before publishing or subscribing to services.
/// Obtain a session via [WifiAwareP2P.startSession].
///
/// Always call [close] when the session is no longer needed to release
/// native resources.
class WifiAwareSession {
  /// Creates a [WifiAwareSession].
  ///
  /// This constructor is used internally by the plugin.
  WifiAwareSession({
    required MethodChannel methodChannel,
    required EventChannel discoveryChannel,
    required EventChannel messagesChannel,
    required EventChannel connectionsChannel,
    required EventChannel transferChannel,
  })  : _methodChannel = methodChannel,
        _peerDiscoveredController =
            StreamController<DiscoveredPeer>.broadcast(),
        _peerLostController = StreamController<String>.broadcast(),
        _messageReceivedController =
            StreamController<PeerMessage>.broadcast(),
        _incomingConnectionController =
            StreamController<DataConnection>.broadcast() {
    _discoveryStream = discoveryChannel.receiveBroadcastStream();
    _messagesStream = messagesChannel.receiveBroadcastStream();
    _connectionsStream = connectionsChannel.receiveBroadcastStream();
    _transferStream = transferChannel.receiveBroadcastStream();

    _discoverySubscription = _discoveryStream.listen(
      (event) {
        final map = Map<String, dynamic>.from(event as Map);
        final type = map['type'] as String;
        if (type == 'discovered') {
          _peerDiscoveredController.add(DiscoveredPeer.fromMap(map));
        } else if (type == 'lost') {
          _peerLostController.add(map['peerId'] as String);
        }
      },
      onError: (Object error) {
        _peerDiscoveredController.addError(error);
        _peerLostController.addError(error);
      },
    );

    _messagesSubscription = _messagesStream.listen(
      (event) {
        final map = Map<String, dynamic>.from(event as Map);
        _messageReceivedController.add(PeerMessage.fromMap(map));
      },
      onError: (Object error) {
        _messageReceivedController.addError(error);
      },
    );

    _connectionsSubscription = _connectionsStream.listen(
      (event) {
        final map = Map<String, dynamic>.from(event as Map);
        final peerId = map['peerId'] as String;
        final connection = DataConnection(
          peerId: peerId,
          methodChannel: _methodChannel,
          dataStream: _transferStream,
          transferStream: _transferStream,
        );
        _connections[peerId] = connection;
        _incomingConnectionController.add(connection);
      },
      onError: (Object error) {
        _incomingConnectionController.addError(error);
      },
    );
  }

  final MethodChannel _methodChannel;
  final StreamController<DiscoveredPeer> _peerDiscoveredController;
  final StreamController<String> _peerLostController;
  final StreamController<PeerMessage> _messageReceivedController;
  final StreamController<DataConnection> _incomingConnectionController;

  late final Stream<dynamic> _discoveryStream;
  late final Stream<dynamic> _messagesStream;
  late final Stream<dynamic> _connectionsStream;
  late final Stream<dynamic> _transferStream;

  StreamSubscription<dynamic>? _discoverySubscription;
  StreamSubscription<dynamic>? _messagesSubscription;
  StreamSubscription<dynamic>? _connectionsSubscription;

  final Map<String, DataConnection> _connections = {};
  bool _closed = false;

  /// Stream of discovered peers.
  Stream<DiscoveredPeer> get onPeerDiscovered =>
      _peerDiscoveredController.stream;

  /// Stream of lost peer IDs (peer went out of range or stopped publishing).
  Stream<String> get onPeerLost => _peerLostController.stream;

  /// Stream of incoming messages from peers.
  Stream<PeerMessage> get onMessageReceived =>
      _messageReceivedController.stream;

  /// Stream of incoming connection requests from peers.
  Stream<DataConnection> get onIncomingConnection =>
      _incomingConnectionController.stream;

  /// Whether this session has been closed.
  bool get isClosed => _closed;

  /// Publish a service so nearby peers can discover this device.
  ///
  /// [serviceName] identifies the service (max 255 bytes, alphanumeric + dots).
  /// [serviceInfo] is optional metadata sent during discovery.
  /// [type] controls how the service is advertised (default: unsolicited).
  ///
  /// Calling this while already publishing will stop the previous publish
  /// and start a new one.
  Future<void> publish({
    required String serviceName,
    Map<String, String>? serviceInfo,
    PublishType type = PublishType.unsolicited,
  }) async {
    _ensureOpen();
    try {
      await _methodChannel.invokeMethod<void>('publish', {
        'serviceName': serviceName,
        'serviceInfo': serviceInfo,
        'type': type.name,
      });
    } on PlatformException catch (e) {
      throw WifiAwareException.fromCode(
        e.code,
        e.message ?? 'Failed to publish',
        e.details,
      );
    }
  }

  /// Subscribe to discover peers publishing the given service.
  ///
  /// [serviceName] is the service to discover.
  /// [type] controls the discovery mode (default: passive).
  ///
  /// Discovered peers are emitted on [onPeerDiscovered]. Lost peers
  /// are emitted on [onPeerLost].
  Future<void> subscribe({
    required String serviceName,
    SubscribeType type = SubscribeType.passive,
  }) async {
    _ensureOpen();
    try {
      await _methodChannel.invokeMethod<void>('subscribe', {
        'serviceName': serviceName,
        'type': type.name,
      });
    } on PlatformException catch (e) {
      throw WifiAwareException.fromCode(
        e.code,
        e.message ?? 'Failed to subscribe',
        e.details,
      );
    }
  }

  /// Send a small message to a discovered peer via L2 messaging.
  ///
  /// [peerId] identifies the target peer. [data] must be <= 255 bytes.
  /// No network connection is needed — this uses Wi-Fi Aware L2 frames.
  ///
  /// For larger data, use [openConnection] to create a [DataConnection].
  Future<void> sendMessage(String peerId, Uint8List data) async {
    _ensureOpen();
    if (data.length > 255) {
      throw const WifiAwareSessionException(
        'L2 message size exceeds 255 bytes. Use DataConnection for larger data.',
      );
    }
    try {
      await _methodChannel.invokeMethod<void>('sendMessage', {
        'peerId': peerId,
        'data': data,
      });
    } on PlatformException catch (e) {
      throw WifiAwareException.fromCode(
        e.code,
        e.message ?? 'Failed to send message',
        e.details,
      );
    }
  }

  /// Open a high-speed data connection to a peer.
  ///
  /// Returns a [DataConnection] for streaming larger payloads such as
  /// photos or files. The connection is established via
  /// Wi-Fi Aware network specifier and socket.
  Future<DataConnection> openConnection(String peerId) async {
    _ensureOpen();
    try {
      await _methodChannel.invokeMethod<void>('openConnection', {
        'peerId': peerId,
      });

      final connection = DataConnection(
        peerId: peerId,
        methodChannel: _methodChannel,
        dataStream: _transferStream,
        transferStream: _transferStream,
      );
      _connections[peerId] = connection;
      return connection;
    } on PlatformException catch (e) {
      throw WifiAwareException.fromCode(
        e.code,
        e.message ?? 'Failed to open connection',
        e.details,
      );
    }
  }

  /// Update the service info metadata while publishing.
  ///
  /// Use this to update status or other metadata without stopping
  /// and restarting the publish.
  Future<void> updateServiceInfo(Map<String, String> serviceInfo) async {
    _ensureOpen();
    try {
      await _methodChannel.invokeMethod<void>('updateServiceInfo', {
        'serviceInfo': serviceInfo,
      });
    } on PlatformException catch (e) {
      throw WifiAwareException.fromCode(
        e.code,
        e.message ?? 'Failed to update service info',
        e.details,
      );
    }
  }

  /// Stop publishing the current service.
  Future<void> stopPublish() async {
    _ensureOpen();
    try {
      await _methodChannel.invokeMethod<void>('stopPublish');
    } on PlatformException catch (e) {
      throw WifiAwareException.fromCode(
        e.code,
        e.message ?? 'Failed to stop publish',
        e.details,
      );
    }
  }

  /// Stop the current subscription.
  Future<void> stopSubscribe() async {
    _ensureOpen();
    try {
      await _methodChannel.invokeMethod<void>('stopSubscribe');
    } on PlatformException catch (e) {
      throw WifiAwareException.fromCode(
        e.code,
        e.message ?? 'Failed to stop subscribe',
        e.details,
      );
    }
  }

  /// Close the session and release all resources.
  ///
  /// All active connections, publish, and subscribe operations are stopped.
  /// After calling this, the session cannot be reused.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;

    // Close all active connections.
    for (final connection in _connections.values) {
      await connection.close();
    }
    _connections.clear();

    await _discoverySubscription?.cancel();
    await _messagesSubscription?.cancel();
    await _connectionsSubscription?.cancel();

    await _peerDiscoveredController.close();
    await _peerLostController.close();
    await _messageReceivedController.close();
    await _incomingConnectionController.close();

    try {
      await _methodChannel.invokeMethod<void>('closeSession');
    } on PlatformException {
      // Ignore errors during cleanup.
    }
  }

  void _ensureOpen() {
    if (_closed) {
      throw const WifiAwareSessionException('Session is closed');
    }
  }
}
