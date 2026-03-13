import 'dart:typed_data';

/// An incoming message from a peer via Wi-Fi Aware L2 messaging.
///
/// L2 messages are limited to approximately 255 bytes. For larger payloads,
/// use [DataConnection] instead.
class PeerMessage {
  /// Creates a [PeerMessage].
  const PeerMessage({
    required this.peerId,
    required this.data,
    required this.receivedAt,
  });

  /// Creates a [PeerMessage] from a platform channel map.
  factory PeerMessage.fromMap(Map<String, dynamic> map) {
    return PeerMessage(
      peerId: map['peerId'] as String,
      data: map['data'] as Uint8List,
      receivedAt: map['receivedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['receivedAt'] as int)
          : DateTime.now(),
    );
  }

  /// The peer that sent this message.
  final String peerId;

  /// The raw message data (max ~255 bytes).
  final Uint8List data;

  /// When this message was received.
  final DateTime receivedAt;

  @override
  String toString() =>
      'PeerMessage(peerId: $peerId, ${data.length} bytes)';
}
