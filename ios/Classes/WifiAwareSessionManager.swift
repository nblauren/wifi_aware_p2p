import Flutter
import Foundation
import Network
import WiFiAware

/// Manages the Wi-Fi Aware session lifecycle, publishing, subscribing,
/// peer discovery, and device pairing on iOS 26+.
///
/// Uses the WiFiAware framework with Network framework integration:
/// - `WAPublishableService` / `WASubscribableService` for service declaration
/// - `NetworkListener` for publishing (accepting incoming connections)
/// - `NetworkBrowser` for subscribing (discovering and connecting to peers)
/// - `WAPairedDevice` for device pairing management
/// - `DeviceDiscoveryUI` for pairing UI
///
/// Device pairing is required before any Wi-Fi Aware connection can be made.
@available(iOS 26, *)
class WifiAwareSessionManager {

    // MARK: - Event handlers (set by plugin)

    var availabilityHandler: BufferedEventStreamHandler?
    var discoveryHandler: BufferedEventStreamHandler?
    var messagesHandler: BufferedEventStreamHandler?
    var connectionsHandler: BufferedEventStreamHandler?

    // MARK: - State

    private(set) var sessionActive = false
    private(set) var publishServiceName: String?
    private(set) var subscribeServiceName: String?

    /// Returns the current service name (publish or subscribe), if any.
    var currentServiceName: String? {
        publishServiceName ?? subscribeServiceName
    }

    /// Currently paired devices for this app.
    private(set) var pairedDevices: [WAPairedDevice.ID: WAPairedDevice] = [:]

    /// Active connections keyed by peerId (device ID string).
    var activeConnections: [String: Any] = [:]

    /// Tasks for ongoing publish/subscribe/pairing operations.
    private var publishTask: Task<Void, Never>?
    private var subscribeTask: Task<Void, Never>?
    private var pairedDevicesTask: Task<Void, Never>?

    // MARK: - Capability checks

    func isSupported(result: @escaping FlutterResult) {
        let features = WACapabilities.supportedFeatures
        NSLog("WiFiAwareP2P: isSupported - features=\(features)")
        result(!features.isEmpty)
    }

    func isAvailable(result: @escaping FlutterResult) {
        let features = WACapabilities.supportedFeatures
        NSLog("WiFiAwareP2P: isAvailable - features=\(features)")
        result(!features.isEmpty)
    }

    func hasPairedDevices(result: @escaping FlutterResult) {
        let hasPaired = !pairedDevices.isEmpty
        NSLog("WiFiAwareP2P: hasPairedDevices=\(hasPaired) count=\(pairedDevices.count)")
        result(hasPaired)
    }

    // MARK: - Session lifecycle

    func startSession(result: @escaping FlutterResult) {
        let features = WACapabilities.supportedFeatures
        guard !features.isEmpty else {
            result(FlutterError(
                code: "NOT_SUPPORTED",
                message: "Wi-Fi Aware is not supported on this device",
                details: nil
            ))
            return
        }
        sessionActive = true

        // Start monitoring paired devices.
        startMonitoringPairedDevices()

        result(nil)
    }

    func closeSession(result: @escaping FlutterResult) {
        publishTask?.cancel()
        publishTask = nil
        subscribeTask?.cancel()
        subscribeTask = nil
        pairedDevicesTask?.cancel()
        pairedDevicesTask = nil

        publishServiceName = nil
        subscribeServiceName = nil
        pairedDevices.removeAll()

        sessionActive = false
        result(nil)
    }

    // MARK: - Paired device monitoring

    private func startMonitoringPairedDevices() {
        pairedDevicesTask?.cancel()
        pairedDevicesTask = Task { [weak self] in
            do {
                for try await updatedDeviceList in WAPairedDevice.allDevices {
                    guard !Task.isCancelled else { return }
                    let oldIds = Set(self?.pairedDevices.keys ?? Dictionary<WAPairedDevice.ID, WAPairedDevice>().keys)
                    let newDevices = updatedDeviceList
                    self?.pairedDevices = newDevices

                    let newIds = Set(newDevices.keys)

                    // Emit newly discovered devices.
                    for id in newIds.subtracting(oldIds) {
                        if let device = newDevices[id] {
                            let peerId = String(describing: id)
                            DispatchQueue.main.async {
                                self?.discoveryHandler?.send(event: [
                                    "type": "discovered",
                                    "peerId": peerId,
                                    "serviceName": self?.subscribeServiceName ?? self?.publishServiceName ?? "",
                                    "serviceInfo": ["name": device.name ?? "Unknown"] as [String: String],
                                    "distanceMm": NSNull(),
                                    "discoveredAt": Int(Date().timeIntervalSince1970 * 1000),
                                ] as [String: Any])
                            }
                        }
                    }

                    // Emit lost devices.
                    for id in oldIds.subtracting(newIds) {
                        let peerId = String(describing: id)
                        DispatchQueue.main.async {
                            self?.discoveryHandler?.send(event: [
                                "type": "lost",
                                "peerId": peerId,
                            ] as [String: Any])
                        }
                    }
                }
            } catch {
                NSLog("WiFiAwareP2P: Failed to monitor paired devices: \(error)")
            }
        }
    }

    // MARK: - Publish

    func publish(
        serviceName: String,
        serviceInfo: [String: String]?,
        type: String,
        result: @escaping FlutterResult
    ) {
        guard sessionActive else {
            result(FlutterError(
                code: "SESSION_ERROR",
                message: "No active session. Call startSession() first.",
                details: nil
            ))
            return
        }

        // Stop any existing publish first (idempotent).
        publishTask?.cancel()
        publishServiceName = serviceName

        // Look up the publishable service from Info.plist declarations.
        guard let service = WAPublishableService.allServices[serviceName] else {
            result(FlutterError(
                code: "SESSION_ERROR",
                message: "Service '\(serviceName)' not declared in Info.plist WiFiAwareServices as Publishable. "
                    + "Available services: \(Array(WAPublishableService.allServices.keys))",
                details: nil
            ))
            return
        }

        publishTask = Task { [weak self] in
            do {
                // Create a NetworkListener to publish the service to all paired devices.
                try await NetworkListener(
                    for: .wifiAware(.connecting(to: service, from: .allPairedDevices)),
                    using: {
                        TCP()
                    }
                )
                .onStateUpdate { listener, state in
                    NSLog("WiFiAwareP2P: Publisher state: \(state)")
                    if case .failed(let error) = state {
                        DispatchQueue.main.async {
                            self?.availabilityHandler?.send(event: false)
                        }
                        NSLog("WiFiAwareP2P: Publish listener failed: \(error)")
                    }
                }
                .run { connection in
                    NSLog("WiFiAwareP2P: Incoming connection: \(connection)")
                    self?.handleIncomingConnection(connection)
                }

            } catch {
                if !Task.isCancelled {
                    NSLog("WiFiAwareP2P: Publish failed: \(error)")
                }
            }
        }

        // Return immediately — the listener runs in the background.
        result(nil)
    }

    // MARK: - Subscribe

    func subscribe(
        serviceName: String,
        type: String,
        result: @escaping FlutterResult
    ) {
        guard sessionActive else {
            result(FlutterError(
                code: "SESSION_ERROR",
                message: "No active session. Call startSession() first.",
                details: nil
            ))
            return
        }

        subscribeTask?.cancel()
        subscribeServiceName = serviceName

        guard let service = WASubscribableService.allServices[serviceName] else {
            result(FlutterError(
                code: "SESSION_ERROR",
                message: "Service '\(serviceName)' not declared in Info.plist WiFiAwareServices as Subscribable. "
                    + "Available services: \(Array(WASubscribableService.allServices.keys))",
                details: nil
            ))
            return
        }

        subscribeTask = Task { [weak self] in
            do {
                let browser = NetworkBrowser(
                    for: .wifiAware(.connecting(to: .allPairedDevices, from: service))
                )
                .onStateUpdate { browser, state in
                    NSLog("WiFiAwareP2P: Browser state: \(state)")
                    if case .failed(let error) = state {
                        NSLog("WiFiAwareP2P: Browser failed: \(error)")
                    }
                }

                // Run the browser and emit discovered endpoints.
                _ = try await browser.run { waEndpoints in
                    guard !Task.isCancelled else { return .finish(waEndpoints.first!) }

                    for endpoint in waEndpoints {
                        let peerId = String(describing: endpoint.device.id)
                        let deviceName = endpoint.device.name

                        DispatchQueue.main.async {
                            self?.discoveryHandler?.send(event: [
                                "type": "discovered",
                                "peerId": peerId,
                                "serviceName": serviceName,
                                "serviceInfo": deviceName != nil ? ["name": deviceName!] : nil as [String: String]?,
                                "distanceMm": NSNull(),
                                "discoveredAt": Int(Date().timeIntervalSince1970 * 1000),
                            ] as [String: Any])
                        }
                    }

                    // Keep browsing.
                    return .continue
                }

            } catch {
                if !Task.isCancelled {
                    NSLog("WiFiAwareP2P: Subscribe failed: \(error)")
                }
            }
        }

        result(nil)
    }

    // MARK: - Stop publish / subscribe

    func stopPublish(result: @escaping FlutterResult) {
        publishTask?.cancel()
        publishTask = nil
        publishServiceName = nil
        result(nil)
    }

    func stopSubscribe(result: @escaping FlutterResult) {
        subscribeTask?.cancel()
        subscribeTask = nil
        subscribeServiceName = nil
        result(nil)
    }

    func updateServiceInfo(serviceInfo: [String: String], result: @escaping FlutterResult) {
        // Wi-Fi Aware on iOS doesn't support updating service info at runtime
        // like Android's TXT records. The service is declared in Info.plist.
        result(FlutterError(
            code: "SESSION_ERROR",
            message: "Updating service info at runtime is not supported on iOS. "
                + "Service metadata is declared in Info.plist.",
            details: nil
        ))
    }

    // MARK: - Connection handling

    private func handleIncomingConnection(_ connection: some Any) {
        // The connection is a NetworkConnection. Extract peer info and notify Dart.
        let peerId = UUID().uuidString // Generate ID for this connection.

        activeConnections[peerId] = connection

        DispatchQueue.main.async { [weak self] in
            self?.connectionsHandler?.send(event: [
                "peerId": peerId,
            ] as [String: Any])
        }
    }
}

/// Wrapper for pre-iOS 26 that returns NOT_SUPPORTED for all operations.
class WifiAwareSessionManagerCompat {
    var availabilityHandler: BufferedEventStreamHandler?
    var discoveryHandler: BufferedEventStreamHandler?
    var messagesHandler: BufferedEventStreamHandler?
    var connectionsHandler: BufferedEventStreamHandler?
    var activeConnections: [String: Any] = [:]

    private var impl: Any?

    init() {
        if #available(iOS 26, *) {
            impl = WifiAwareSessionManager()
        }
    }

    @available(iOS 26, *)
    var manager: WifiAwareSessionManager {
        impl as! WifiAwareSessionManager
    }

    /// Returns the current service name from the underlying manager.
    var currentServiceName: String? {
        if #available(iOS 26, *) {
            return manager.currentServiceName
        }
        return nil
    }

    func wireUpHandlers() {
        if #available(iOS 26, *) {
            manager.availabilityHandler = availabilityHandler
            manager.discoveryHandler = discoveryHandler
            manager.messagesHandler = messagesHandler
            manager.connectionsHandler = connectionsHandler
        }
    }

    func isSupported(result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            manager.isSupported(result: result)
        } else {
            result(false)
        }
    }

    func isAvailable(result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            manager.isAvailable(result: result)
        } else {
            result(false)
        }
    }

    func hasPairedDevices(result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            manager.hasPairedDevices(result: result)
        } else {
            // Android/pre-iOS 26: pairing not needed, always return true
            result(true)
        }
    }

    func startSession(result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            manager.startSession(result: result)
        } else {
            notSupported(result: result)
        }
    }

    func closeSession(result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            manager.closeSession(result: result)
        } else {
            result(nil)
        }
    }

    func publish(serviceName: String, serviceInfo: [String: String]?, type: String, result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            manager.publish(serviceName: serviceName, serviceInfo: serviceInfo, type: type, result: result)
        } else {
            notSupported(result: result)
        }
    }

    func subscribe(serviceName: String, type: String, result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            manager.subscribe(serviceName: serviceName, type: type, result: result)
        } else {
            notSupported(result: result)
        }
    }

    func stopPublish(result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            manager.stopPublish(result: result)
        } else {
            result(nil)
        }
    }

    func stopSubscribe(result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            manager.stopSubscribe(result: result)
        } else {
            result(nil)
        }
    }

    func updateServiceInfo(serviceInfo: [String: String], result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            manager.updateServiceInfo(serviceInfo: serviceInfo, result: result)
        } else {
            notSupported(result: result)
        }
    }

    private func notSupported(result: @escaping FlutterResult) {
        result(FlutterError(
            code: "NOT_SUPPORTED",
            message: "Wi-Fi Aware requires iOS 26 or later",
            details: nil
        ))
    }
}
