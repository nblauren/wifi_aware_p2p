import 'dart:async';

import 'package:flutter/services.dart';

import 'exceptions.dart';
import 'wifi_aware_session.dart';

/// Main entry point for Wi-Fi Aware P2P communication.
///
/// Provides static methods to check device support, monitor availability,
/// and start sessions for peer discovery and communication.
///
/// ```dart
/// if (await WifiAwareP2P.isSupported()) {
///   final session = await WifiAwareP2P.startSession();
///   await session.publish(serviceName: 'com.example.myapp');
/// }
/// ```
class WifiAwareP2P {
  WifiAwareP2P._();

  static const MethodChannel _methodChannel =
      MethodChannel('wifi_aware_p2p/methods');

  static const EventChannel _availabilityChannel =
      EventChannel('wifi_aware_p2p/availability');

  static const EventChannel _discoveryChannel =
      EventChannel('wifi_aware_p2p/discovery');

  static const EventChannel _messagesChannel =
      EventChannel('wifi_aware_p2p/messages');

  static const EventChannel _connectionsChannel =
      EventChannel('wifi_aware_p2p/connections');

  static const EventChannel _transferChannel =
      EventChannel('wifi_aware_p2p/transfer');

  static Stream<bool>? _availabilityStream;

  /// Check if Wi-Fi Aware is supported on this device.
  ///
  /// Returns `true` if the device hardware and OS version support Wi-Fi Aware.
  /// Returns `false` on unsupported devices without throwing.
  static Future<bool> isSupported() async {
    try {
      final result =
          await _methodChannel.invokeMethod<bool>('isSupported');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Check if Wi-Fi Aware is currently available.
  ///
  /// Even on supported devices, Wi-Fi Aware may be unavailable if Wi-Fi
  /// is disabled or the hardware is otherwise occupied. Monitor
  /// [onAvailabilityChanged] for runtime changes.
  static Future<bool> isAvailable() async {
    try {
      final result =
          await _methodChannel.invokeMethod<bool>('isAvailable');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Stream of availability changes.
  ///
  /// Emits `true` when Wi-Fi Aware becomes available and `false` when
  /// it becomes unavailable (e.g., user toggles Wi-Fi off).
  static Stream<bool> get onAvailabilityChanged {
    _availabilityStream ??= _availabilityChannel
        .receiveBroadcastStream()
        .map((event) => event as bool);
    return _availabilityStream!;
  }

  /// Check if there are any paired Wi-Fi Aware devices.
  ///
  /// On iOS, Wi-Fi Aware requires device pairing before communication.
  /// Use [requestPairing] to initiate pairing if this returns `false`.
  /// On Android, this always returns `true` (pairing not required).
  static Future<bool> hasPairedDevices() async {
    try {
      final result =
          await _methodChannel.invokeMethod<bool>('hasPairedDevices');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Request pairing with a nearby Wi-Fi Aware device.
  ///
  /// On iOS, this presents the system `DeviceDiscoveryUI` sheet that
  /// lets the user select a nearby device to pair with. Pairing persists
  /// across app launches — users only need to pair once per peer.
  ///
  /// Returns `true` if a device was successfully paired, `false` if the
  /// user cancelled or pairing failed.
  ///
  /// On Android, this is a no-op that returns `true` (pairing not required).
  static Future<bool> requestPairing() async {
    try {
      final result =
          await _methodChannel.invokeMethod<bool>('requestPairing');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Start a Wi-Fi Aware session.
  ///
  /// Must be called before [WifiAwareSession.publish] or
  /// [WifiAwareSession.subscribe]. Returns a [WifiAwareSession] that
  /// must be [WifiAwareSession.close]d when no longer needed.
  ///
  /// Throws [WifiAwareNotSupportedException] if the device doesn't
  /// support Wi-Fi Aware, or [WifiAwareNotAvailableException] if Wi-Fi
  /// Aware is currently unavailable.
  static Future<WifiAwareSession> startSession() async {
    try {
      await _methodChannel.invokeMethod<void>('startSession');
      return WifiAwareSession(
        methodChannel: _methodChannel,
        discoveryChannel: _discoveryChannel,
        messagesChannel: _messagesChannel,
        connectionsChannel: _connectionsChannel,
        transferChannel: _transferChannel,
      );
    } on PlatformException catch (e) {
      throw WifiAwareException.fromCode(
        e.code,
        e.message ?? 'Failed to start session',
        e.details,
      );
    }
  }
}
