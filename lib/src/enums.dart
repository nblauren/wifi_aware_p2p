/// The type of publish operation.
///
/// Determines how the published service interacts with subscribers.
enum PublishType {
  /// An unsolicited publish sends beacons; passive subscribers can discover it.
  unsolicited,

  /// A solicited publish only responds to active subscriber queries.
  solicited,
}

/// The type of subscribe operation.
///
/// Determines how the subscription discovers published services.
enum SubscribeType {
  /// A passive subscribe listens for unsolicited publish beacons.
  passive,

  /// An active subscribe sends queries; solicited publishers respond.
  active,
}
