/// Flutter plugin for Wi-Fi Aware (NAN) peer-to-peer discovery and
/// communication.
///
/// Enables direct device-to-device messaging and data transfer without
/// internet, access points, or servers using Wi-Fi Aware / Neighbor
/// Awareness Networking.
///
/// ## Quick Start
///
/// ```dart
/// import 'package:wifi_aware_p2p/wifi_aware_p2p.dart';
///
/// // Check support and start a session.
/// if (await WifiAwareP2P.isSupported()) {
///   final session = await WifiAwareP2P.startSession();
///
///   // Publish a service.
///   await session.publish(serviceName: 'com.example.chat');
///
///   // Subscribe to discover peers.
///   await session.subscribe(serviceName: 'com.example.chat');
///   session.onPeerDiscovered.listen((peer) {
///     print('Found: ${peer.peerId}');
///   });
/// }
/// ```
library;

export 'src/data_connection.dart';
export 'src/enums.dart';
export 'src/exceptions.dart';
export 'src/models/discovered_peer.dart';
export 'src/models/peer_message.dart';
export 'src/models/transfer_progress.dart';
export 'src/wifi_aware_p2p_impl.dart';
export 'src/wifi_aware_session.dart';
