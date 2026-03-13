# wifi_aware_p2p

A Flutter plugin for Wi-Fi Aware (NAN — Neighbor Awareness Networking) peer-to-peer discovery and communication. Enables direct device-to-device messaging and data transfer without internet, access points, or servers.

## Platform Support

| Feature | Android | iOS |
|---|---|---|
| Minimum Version | API 26 (Android 8.0) | iOS 26 |
| Discovery | WifiAwareManager | WASubscriberBrowser + NWBrowser |
| L2 Messaging | DiscoverySession.sendMessage | NWConnection (framed) |
| Data Connection | WifiAwareNetworkSpecifier + Socket | NWConnection (framed) |
| Ranging (distance) | Wi-Fi RTT (if supported) | Not yet available |

## Installation

Add to your `pubspec.yaml`:

```yaml
dependencies:
  wifi_aware_p2p: ^0.1.0
```

### Android Setup

**Minimum SDK**: Set `minSdkVersion 26` in `android/app/build.gradle`.

**Permissions**: Add to `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />
<uses-permission android:name="android.permission.CHANGE_WIFI_STATE" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<!-- Android 13+ -->
<uses-permission android:name="android.permission.NEARBY_WIFI_DEVICES"
    android:usesPermissionFlags="neverForBody" />
```

You must request location and nearby devices permissions at runtime before using the plugin. Use the [permission_handler](https://pub.dev/packages/permission_handler) package or similar.

### iOS Setup

**Minimum deployment target**: iOS 26. Requires Xcode with iOS 26 SDK.

**Supported devices**: iPhone 12+, iPad (10th gen)+, iPad Air (4th gen)+, iPad Pro 11" (3rd gen)+, iPad Pro 12.9" (5th gen)+, iPad mini (6th gen)+.

**Entitlement**: Your app must have the `com.apple.developer.wifi-aware` entitlement.

Add to `ios/Runner/Info.plist`:

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>This app uses Wi-Fi Aware to discover and communicate with nearby devices.</string>
<key>WiFiAwareServices</key>
<dict>
    <key>_your-service-name._tcp</key>
    <dict>
        <key>Publishable</key>
        <dict/>
        <key>Subscribable</key>
        <dict/>
    </dict>
</dict>
```

Service names must follow [RFC 6763 § 4.1.2](https://tools.ietf.org/html/rfc6763#section-4.1.2) format: `_service-name._tcp`.

## Quick Start

```dart
import 'package:wifi_aware_p2p/wifi_aware_p2p.dart';

// 1. Check support
if (!await WifiAwareP2P.isSupported()) {
  print('Wi-Fi Aware not supported');
  return;
}

// 2. Start a session
final session = await WifiAwareP2P.startSession();

// 3. Publish your service
await session.publish(
  serviceName: 'com.example.myapp',
  serviceInfo: {'name': 'Alice'},
);

// 4. Subscribe to discover peers
await session.subscribe(serviceName: 'com.example.myapp');

// 5. Listen for peers
session.onPeerDiscovered.listen((peer) {
  print('Found ${peer.peerId}: ${peer.serviceInfo}');
});

// 6. Send a message
session.onPeerDiscovered.listen((peer) async {
  final data = Uint8List.fromList(utf8.encode('Hello!'));
  await session.sendMessage(peer.peerId, data);
});

// 7. Receive messages
session.onMessageReceived.listen((msg) {
  print('From ${msg.peerId}: ${utf8.decode(msg.data)}');
});

// 8. Clean up
await session.close();
```

## API Reference

### WifiAwareP2P

| Method | Description |
|---|---|
| `isSupported()` | Check if device hardware supports Wi-Fi Aware |
| `isAvailable()` | Check if Wi-Fi Aware is currently usable |
| `onAvailabilityChanged` | Stream of availability changes |
| `startSession()` | Start a session (required before publish/subscribe) |

### WifiAwareSession

| Method | Description |
|---|---|
| `publish(...)` | Publish a service for discovery |
| `subscribe(...)` | Subscribe to discover peers |
| `onPeerDiscovered` | Stream of discovered peers |
| `onPeerLost` | Stream of lost peer IDs |
| `sendMessage(peerId, data)` | Send L2 message (max 255 bytes) |
| `onMessageReceived` | Stream of incoming messages |
| `openConnection(peerId)` | Open high-speed data connection |
| `onIncomingConnection` | Stream of incoming connections |
| `updateServiceInfo(info)` | Update metadata while publishing |
| `stopPublish()` | Stop publishing |
| `stopSubscribe()` | Stop subscribing |
| `close()` | Close session and release resources |

### DataConnection

| Method | Description |
|---|---|
| `send(data)` | Send binary data |
| `sendStream(data, chunkSize)` | Send large data with chunked transfer |
| `onDataReceived` | Stream of incoming data |
| `onSendProgress` | Send progress (0.0 to 1.0) |
| `onReceiveProgress` | Receive progress stream |
| `close()` | Close connection |

### Models

- **DiscoveredPeer** — peerId, serviceName, serviceInfo, distanceMm, discoveredAt
- **PeerMessage** — peerId, data, receivedAt
- **TransferProgress** — peerId, bytesTransferred, totalBytes, progress

### Enums

- **PublishType** — `unsolicited` (default), `solicited`
- **SubscribeType** — `passive` (default), `active`

### Exceptions

All exceptions extend `WifiAwareException`:

| Exception | When |
|---|---|
| `WifiAwareNotSupportedException` | Device doesn't support Wi-Fi Aware |
| `WifiAwareNotAvailableException` | Wi-Fi Aware supported but currently unavailable |
| `WifiAwareSessionException` | Error during session operations |
| `WifiAwareConnectionException` | Error establishing/maintaining connection |
| `WifiAwareTransferException` | Error during data transfer |

## Data Transfer

### L2 Messages (Small Data)

For messages up to 255 bytes, use `sendMessage()`. No network connection is needed — these use Wi-Fi Aware L2 frames directly.

```dart
final data = Uint8List.fromList(utf8.encode('Hello'));
await session.sendMessage(peerId, data);
```

### DataConnection (Large Data)

For larger payloads (photos, files), open a `DataConnection`:

```dart
final conn = await session.openConnection(peerId);

// Send with progress
conn.onSendProgress.listen((progress) => print('${(progress * 100).toInt()}%'));
await conn.sendStream(fileBytes, chunkSize: 65536);

// Receive
conn.onDataReceived.listen((data) => handleData(data));

await conn.close();
```

## Troubleshooting

### Wi-Fi Aware not supported
- **Android**: Requires API 26+ and device hardware support. Not all Android devices support Wi-Fi Aware. Check `WifiAwareP2P.isSupported()`.
- **iOS**: Requires iOS 26+ and compatible hardware.

### Wi-Fi Aware not available
- Ensure Wi-Fi is enabled on the device.
- Location services must be enabled on Android.
- Check `WifiAwareP2P.isAvailable()` and listen to `onAvailabilityChanged`.

### Permissions denied
- **Android**: You must request `ACCESS_FINE_LOCATION` at runtime (all versions) and `NEARBY_WIFI_DEVICES` on Android 13+.
- **iOS**: Ensure Info.plist keys are configured.

### Peers not discovering each other
- Both devices must be on the same Wi-Fi Aware cluster (automatic, but can take a few seconds).
- Service names must match exactly.
- Ensure one device is publishing and the other is subscribing.
- Publish type and subscribe type must be compatible: `unsolicited` ↔ `passive`, `solicited` ↔ `active`.

### Messages not received
- L2 messages are best-effort and not guaranteed. For reliable delivery, implement acknowledgment logic.
- Message size must be ≤ 255 bytes.

### Connection failures
- Data connections require both devices to be in range and the Wi-Fi Aware session to be active.
- Only one `DataConnection` per peer pair at a time.

## Limitations

- **L2 message size**: Maximum ~255 bytes per message.
- **Service name**: Must be alphanumeric + dots, max 255 bytes (e.g., `com.example.myservice`).
- **Range**: Typically 20-50 meters, varies by device hardware.
- **Cluster formation**: Devices must be in the same Wi-Fi Aware cluster. Formation is automatic but may take a few seconds.
- **Battery**: Wi-Fi Aware discovery uses additional power. Stop sessions when not needed.
- **Android emulator**: Wi-Fi Aware is not available on emulators. Test on physical devices.
- **iOS**: Wi-Fi Aware support is new in iOS 26. API surface may evolve.
- **No auto-reconnect**: If Wi-Fi is toggled off, sessions are invalidated. The app must handle reconnection.
- **Concurrent sessions**: Android limits the number of concurrent Wi-Fi Aware sessions per device.

## Example

See the [example app](example/) for a complete demo with peer discovery, messaging, and file transfer.

## License

MIT — see [LICENSE](LICENSE).
