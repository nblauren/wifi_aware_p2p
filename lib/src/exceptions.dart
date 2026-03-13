/// Base exception for all Wi-Fi Aware errors.
class WifiAwareException implements Exception {
  /// Creates a [WifiAwareException].
  const WifiAwareException(this.message, {this.code, this.nativeError});

  /// Creates a [WifiAwareException] from a [PlatformException]-like map.
  factory WifiAwareException.fromCode(String code, String message,
      [dynamic details,]) {
    switch (code) {
      case 'NOT_SUPPORTED':
        return WifiAwareNotSupportedException(message, nativeError: details);
      case 'NOT_AVAILABLE':
        return WifiAwareNotAvailableException(message, nativeError: details);
      case 'SESSION_ERROR':
        return WifiAwareSessionException(message, nativeError: details);
      case 'CONNECTION_ERROR':
        return WifiAwareConnectionException(message, nativeError: details);
      case 'TRANSFER_ERROR':
        return WifiAwareTransferException(message, nativeError: details);
      default:
        return WifiAwareException(message, code: code, nativeError: details);
    }
  }

  /// A human-readable description of the error.
  final String message;

  /// An optional error code from the native platform.
  final String? code;

  /// The underlying native error, if any.
  final dynamic nativeError;

  @override
  String toString() => 'WifiAwareException($code): $message';
}

/// Wi-Fi Aware is not supported on this device.
class WifiAwareNotSupportedException extends WifiAwareException {
  /// Creates a [WifiAwareNotSupportedException].
  const WifiAwareNotSupportedException(
    super.message, {
    super.nativeError,
  }) : super(code: 'NOT_SUPPORTED');
}

/// Wi-Fi Aware is supported but not currently available.
///
/// This typically means Wi-Fi is disabled or the hardware is in use.
class WifiAwareNotAvailableException extends WifiAwareException {
  /// Creates a [WifiAwareNotAvailableException].
  const WifiAwareNotAvailableException(
    super.message, {
    super.nativeError,
  }) : super(code: 'NOT_AVAILABLE');
}

/// An error occurred during session operations (publish, subscribe, etc).
class WifiAwareSessionException extends WifiAwareException {
  /// Creates a [WifiAwareSessionException].
  const WifiAwareSessionException(
    super.message, {
    super.nativeError,
  }) : super(code: 'SESSION_ERROR');
}

/// An error occurred while establishing or maintaining a data connection.
class WifiAwareConnectionException extends WifiAwareException {
  /// Creates a [WifiAwareConnectionException].
  const WifiAwareConnectionException(
    super.message, {
    super.nativeError,
  }) : super(code: 'CONNECTION_ERROR');
}

/// An error occurred during data transfer.
class WifiAwareTransferException extends WifiAwareException {
  /// Creates a [WifiAwareTransferException].
  const WifiAwareTransferException(
    super.message, {
    super.nativeError,
  }) : super(code: 'TRANSFER_ERROR');
}
