import 'dart:async';
import 'package:flutter/services.dart';

import 'exceptions.dart';
import 'models/transfer_progress.dart';

/// A high-speed data connection to a specific peer.
///
/// Created via [WifiAwareSession.openConnection] or received through
/// [WifiAwareSession.onIncomingConnection]. Supports both one-shot sends
/// and chunked streaming for large payloads.
///
/// Always call [close] when done to release native resources.
class DataConnection {
  /// Creates a [DataConnection].
  ///
  /// This constructor is used internally by the plugin. Use
  /// [WifiAwareSession.openConnection] to create connections.
  DataConnection({
    required this.peerId,
    required MethodChannel methodChannel,
    required Stream<dynamic> dataStream,
    required Stream<dynamic> transferStream,
  })  : _methodChannel = methodChannel,
        _dataStreamController = StreamController<Uint8List>.broadcast(),
        _sendProgressController = StreamController<double>.broadcast(),
        _receiveProgressController =
            StreamController<TransferProgress>.broadcast() {
    _dataSubscription = dataStream
        .where((event) => event is Map && event['peerId'] == peerId)
        .listen(
      (event) {
        final map = Map<String, dynamic>.from(event as Map);
        _dataStreamController.add(map['data'] as Uint8List);
      },
      onError: (Object error) {
        _dataStreamController.addError(error);
      },
    );

    _transferSubscription = transferStream
        .where((event) => event is Map && event['peerId'] == peerId)
        .listen(
      (event) {
        final map = Map<String, dynamic>.from(event as Map);
        final type = map['type'] as String;
        if (type == 'send') {
          final progress = (map['progress'] as num).toDouble();
          _sendProgressController.add(progress);
        } else if (type == 'receive') {
          _receiveProgressController.add(TransferProgress.fromMap(map));
        }
      },
      onError: (Object error) {
        _sendProgressController.addError(error);
        _receiveProgressController.addError(error);
      },
    );
  }

  /// The peer this connection is with.
  final String peerId;

  final MethodChannel _methodChannel;
  final StreamController<Uint8List> _dataStreamController;
  final StreamController<double> _sendProgressController;
  final StreamController<TransferProgress> _receiveProgressController;
  StreamSubscription<dynamic>? _dataSubscription;
  StreamSubscription<dynamic>? _transferSubscription;
  bool _closed = false;

  /// Stream of incoming data from the peer.
  Stream<Uint8List> get onDataReceived => _dataStreamController.stream;

  /// Progress stream for ongoing send operations (0.0 to 1.0).
  Stream<double> get onSendProgress => _sendProgressController.stream;

  /// Progress stream for ongoing receive operations.
  Stream<TransferProgress> get onReceiveProgress =>
      _receiveProgressController.stream;

  /// Whether this connection has been closed.
  bool get isClosed => _closed;

  /// Send binary data over the connection.
  ///
  /// For payloads larger than a few KB, consider using [sendStream] instead
  /// for progress reporting.
  Future<void> send(Uint8List data) async {
    _ensureOpen();
    try {
      await _methodChannel.invokeMethod<void>('sendData', {
        'peerId': peerId,
        'data': data,
      });
    } on PlatformException catch (e) {
      throw WifiAwareException.fromCode(
        e.code,
        e.message ?? 'Failed to send data',
        e.details,
      );
    }
  }

  /// Stream binary data in chunks for large payloads.
  ///
  /// [data] is the full payload to send. [chunkSize] controls the size of
  /// each chunk in bytes (default 32KB). Progress is reported via
  /// [onSendProgress].
  Future<void> sendStream(Uint8List data, {int chunkSize = 32768}) async {
    _ensureOpen();
    try {
      await _methodChannel.invokeMethod<void>('sendStreamData', {
        'peerId': peerId,
        'data': data,
        'chunkSize': chunkSize,
      });
    } on PlatformException catch (e) {
      throw WifiAwareException.fromCode(
        e.code,
        e.message ?? 'Failed to stream data',
        e.details,
      );
    }
  }

  /// Close this connection and release associated resources.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _dataSubscription?.cancel();
    await _transferSubscription?.cancel();
    await _dataStreamController.close();
    await _sendProgressController.close();
    await _receiveProgressController.close();
    try {
      await _methodChannel.invokeMethod<void>('closeConnection', {
        'peerId': peerId,
      });
    } on PlatformException {
      // Ignore errors during cleanup.
    }
  }

  void _ensureOpen() {
    if (_closed) {
      throw const WifiAwareConnectionException(
        'Connection is closed',
      );
    }
  }
}
