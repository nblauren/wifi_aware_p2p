/// A peer discovered via Wi-Fi Aware service discovery.
class DiscoveredPeer {
  /// Creates a [DiscoveredPeer].
  const DiscoveredPeer({
    required this.peerId,
    required this.serviceName,
    this.serviceInfo,
    this.distanceMm,
    required this.discoveredAt,
  });

  /// Creates a [DiscoveredPeer] from a platform channel map.
  factory DiscoveredPeer.fromMap(Map<String, dynamic> map) {
    return DiscoveredPeer(
      peerId: map['peerId'] as String,
      serviceName: map['serviceName'] as String,
      serviceInfo: map['serviceInfo'] != null
          ? Map<String, String>.from(map['serviceInfo'] as Map)
          : null,
      distanceMm: map['distanceMm'] as int?,
      discoveredAt: map['discoveredAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['discoveredAt'] as int)
          : DateTime.now(),
    );
  }

  /// Unique identifier for this peer within the current session.
  final String peerId;

  /// The service name the peer is publishing.
  final String serviceName;

  /// Optional metadata included by the publishing peer.
  final Map<String, String>? serviceInfo;

  /// Distance to the peer in millimeters, if Wi-Fi RTT ranging is supported.
  final int? distanceMm;

  /// When this peer was discovered.
  final DateTime discoveredAt;

  /// Converts this peer to a map for serialization.
  Map<String, dynamic> toMap() {
    return {
      'peerId': peerId,
      'serviceName': serviceName,
      'serviceInfo': serviceInfo,
      'distanceMm': distanceMm,
      'discoveredAt': discoveredAt.millisecondsSinceEpoch,
    };
  }

  @override
  String toString() =>
      'DiscoveredPeer(peerId: $peerId, serviceName: $serviceName, '
      'distanceMm: $distanceMm)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveredPeer &&
          runtimeType == other.runtimeType &&
          peerId == other.peerId;

  @override
  int get hashCode => peerId.hashCode;
}
