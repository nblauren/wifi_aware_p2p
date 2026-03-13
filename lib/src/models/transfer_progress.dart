/// Progress information for an ongoing data transfer.
class TransferProgress {
  /// Creates a [TransferProgress].
  const TransferProgress({
    required this.peerId,
    required this.bytesTransferred,
    required this.totalBytes,
  });

  /// Creates a [TransferProgress] from a platform channel map.
  factory TransferProgress.fromMap(Map<String, dynamic> map) {
    return TransferProgress(
      peerId: map['peerId'] as String,
      bytesTransferred: map['bytesTransferred'] as int,
      totalBytes: map['totalBytes'] as int,
    );
  }

  /// The peer this transfer is associated with.
  final String peerId;

  /// Number of bytes transferred so far.
  final int bytesTransferred;

  /// Total number of bytes to transfer.
  final int totalBytes;

  /// Progress as a fraction from 0.0 to 1.0.
  double get progress => totalBytes > 0 ? bytesTransferred / totalBytes : 0;

  @override
  String toString() =>
      'TransferProgress(peerId: $peerId, '
      '$bytesTransferred/$totalBytes bytes, '
      '${(progress * 100).toStringAsFixed(1)}%)';
}
