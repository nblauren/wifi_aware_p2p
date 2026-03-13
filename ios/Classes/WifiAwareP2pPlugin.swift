import Flutter
import UIKit
import Network
import WiFiAware
import DeviceDiscoveryUI

/// Main plugin class for the wifi_aware_p2p Flutter plugin on iOS.
///
/// Registers method and event channels and delegates all Wi-Fi Aware
/// operations to `WifiAwareSessionManager` and `DataTransferManager`.
///
/// Wi-Fi Aware is available starting iOS 26. On older iOS versions,
/// methods that require Wi-Fi Aware return `NOT_SUPPORTED` errors.
public class WifiAwareP2pPlugin: NSObject, FlutterPlugin {

    // MARK: - Channel names

    private static let methodChannelName = "wifi_aware_p2p/methods"
    private static let availabilityChannelName = "wifi_aware_p2p/availability"
    private static let discoveryChannelName = "wifi_aware_p2p/discovery"
    private static let messagesChannelName = "wifi_aware_p2p/messages"
    private static let connectionsChannelName = "wifi_aware_p2p/connections"
    private static let transferChannelName = "wifi_aware_p2p/transfer"

    // MARK: - Managers

    private let sessionManager = WifiAwareSessionManagerCompat()
    private let dataTransferManager = DataTransferManager()

    // MARK: - Event stream handlers

    private let availabilityStreamHandler = BufferedEventStreamHandler()
    private let discoveryStreamHandler = BufferedEventStreamHandler()
    private let messagesStreamHandler = BufferedEventStreamHandler()
    private let connectionsStreamHandler = BufferedEventStreamHandler()
    private let transferStreamHandler = BufferedEventStreamHandler()

    // MARK: - FlutterPlugin registration

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = WifiAwareP2pPlugin()

        // Method channel.
        let methodChannel = FlutterMethodChannel(
            name: methodChannelName,
            binaryMessenger: registrar.messenger()
        )
        registrar.addMethodCallDelegate(instance, channel: methodChannel)

        // Event channels.
        let availabilityChannel = FlutterEventChannel(
            name: availabilityChannelName,
            binaryMessenger: registrar.messenger()
        )
        availabilityChannel.setStreamHandler(instance.availabilityStreamHandler)

        let discoveryChannel = FlutterEventChannel(
            name: discoveryChannelName,
            binaryMessenger: registrar.messenger()
        )
        discoveryChannel.setStreamHandler(instance.discoveryStreamHandler)

        let messagesChannel = FlutterEventChannel(
            name: messagesChannelName,
            binaryMessenger: registrar.messenger()
        )
        messagesChannel.setStreamHandler(instance.messagesStreamHandler)

        let connectionsChannel = FlutterEventChannel(
            name: connectionsChannelName,
            binaryMessenger: registrar.messenger()
        )
        connectionsChannel.setStreamHandler(instance.connectionsStreamHandler)

        let transferChannel = FlutterEventChannel(
            name: transferChannelName,
            binaryMessenger: registrar.messenger()
        )
        transferChannel.setStreamHandler(instance.transferStreamHandler)

        // Wire up event handlers to managers.
        instance.sessionManager.availabilityHandler = instance.availabilityStreamHandler
        instance.sessionManager.discoveryHandler = instance.discoveryStreamHandler
        instance.sessionManager.messagesHandler = instance.messagesStreamHandler
        instance.sessionManager.connectionsHandler = instance.connectionsStreamHandler
        instance.sessionManager.wireUpHandlers()

        instance.dataTransferManager.connectionsHandler = instance.connectionsStreamHandler
        instance.dataTransferManager.transferHandler = instance.transferStreamHandler
        instance.dataTransferManager.sessionManager = instance.sessionManager

        // Also give the data transfer manager access to messagesHandler
        // so it can deliver received small messages.
        instance.dataTransferManager.messagesHandler = instance.messagesStreamHandler
    }

    // MARK: - FlutterMethodCallHandler

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]

        switch call.method {

        // --- Device capability checks ---

        case "isSupported":
            sessionManager.isSupported(result: result)

        case "isAvailable":
            sessionManager.isAvailable(result: result)

        case "hasPairedDevices":
            sessionManager.hasPairedDevices(result: result)

        case "requestPairing":
            requestPairing(result: result)

        // --- Session lifecycle ---

        case "startSession":
            sessionManager.startSession(result: result)

        case "closeSession":
            dataTransferManager.closeAll()
            sessionManager.closeSession(result: result)

        // --- Publish / Subscribe ---

        case "publish":
            guard let serviceName = args?["serviceName"] as? String else {
                result(FlutterError(code: "INVALID_ARGUMENT",
                                    message: "serviceName is required",
                                    details: nil))
                return
            }
            let serviceInfo = args?["serviceInfo"] as? [String: String]
            let type = args?["type"] as? String ?? "unsolicited"
            sessionManager.publish(serviceName: serviceName, serviceInfo: serviceInfo, type: type, result: result)

        case "subscribe":
            guard let serviceName = args?["serviceName"] as? String else {
                result(FlutterError(code: "INVALID_ARGUMENT",
                                    message: "serviceName is required",
                                    details: nil))
                return
            }
            let type = args?["type"] as? String ?? "passive"
            sessionManager.subscribe(serviceName: serviceName, type: type, result: result)

        case "stopPublish":
            sessionManager.stopPublish(result: result)

        case "stopSubscribe":
            sessionManager.stopSubscribe(result: result)

        case "updateServiceInfo":
            guard let serviceInfo = args?["serviceInfo"] as? [String: String] else {
                result(FlutterError(code: "INVALID_ARGUMENT",
                                    message: "serviceInfo is required",
                                    details: nil))
                return
            }
            sessionManager.updateServiceInfo(serviceInfo: serviceInfo, result: result)

        // --- L2 Messaging ---

        case "sendMessage":
            guard let peerId = args?["peerId"] as? String else {
                result(FlutterError(code: "INVALID_ARGUMENT",
                                    message: "peerId is required",
                                    details: nil))
                return
            }
            guard let data = args?["data"] as? FlutterStandardTypedData else {
                result(FlutterError(code: "INVALID_ARGUMENT",
                                    message: "data is required",
                                    details: nil))
                return
            }
            // On iOS, "L2 messaging" is sent over a NWConnection to the peer.
            dataTransferManager.sendSmallMessage(peerId: peerId, data: data, result: result)

        // --- Data connections ---

        case "openConnection":
            guard let peerId = args?["peerId"] as? String else {
                result(FlutterError(code: "INVALID_ARGUMENT",
                                    message: "peerId is required",
                                    details: nil))
                return
            }
            dataTransferManager.openConnection(peerId: peerId, result: result)

        case "closeConnection":
            guard let peerId = args?["peerId"] as? String else {
                result(FlutterError(code: "INVALID_ARGUMENT",
                                    message: "peerId is required",
                                    details: nil))
                return
            }
            dataTransferManager.closeConnection(peerId: peerId, result: result)

        // --- Data transfer ---

        case "sendData":
            guard let peerId = args?["peerId"] as? String,
                  let data = args?["data"] as? FlutterStandardTypedData else {
                result(FlutterError(code: "INVALID_ARGUMENT",
                                    message: "peerId and data are required",
                                    details: nil))
                return
            }
            dataTransferManager.sendData(peerId: peerId, data: data, result: result)

        case "sendStreamData":
            guard let peerId = args?["peerId"] as? String,
                  let data = args?["data"] as? FlutterStandardTypedData else {
                result(FlutterError(code: "INVALID_ARGUMENT",
                                    message: "peerId and data are required",
                                    details: nil))
                return
            }
            let chunkSize = args?["chunkSize"] as? Int ?? 32768
            dataTransferManager.sendStreamData(peerId: peerId, data: data, chunkSize: chunkSize, result: result)

        // --- Unknown method ---

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Pairing

    /// Present the system DDDevicePairingViewController to pair with a nearby device.
    private func requestPairing(result: @escaping FlutterResult) {
        if #available(iOS 26, *) {
            guard let rootVC = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow })?
                .rootViewController else {
                result(FlutterError(
                    code: "SESSION_ERROR",
                    message: "No root view controller available",
                    details: nil
                ))
                return
            }

            // Find the topmost presented view controller.
            var topVC = rootVC
            while let presented = topVC.presentedViewController {
                topVC = presented
            }

            // Look up the publishable service to use as a ListenerProvider.
            let serviceName = sessionManager.currentServiceName ?? "anchor"
            guard let service = WAPublishableService.allServices[serviceName] else {
                result(FlutterError(
                    code: "SESSION_ERROR",
                    message: "Service '\(serviceName)' not declared in Info.plist",
                    details: nil
                ))
                return
            }

            // Create a WAPublisherListener (conforms to ListenerProvider)
            // for use with DDDevicePairingViewController.
            let listenerProvider = WAPublisherListener.wifiAware(
                .connecting(to: service, from: .userSpecifiedDevices)
            )

            let pairingVC = DDDevicePairingViewController(
                listenerProvider: listenerProvider,
                access: .default
            )

            // Use a dismissal observer to detect when the user finishes pairing.
            let observer = PairingDismissalObserver(
                pairingVC: pairingVC,
                sessionManager: sessionManager
            ) { paired in
                result(paired)
            }
            // Retain the observer until dismissal completes.
            objc_setAssociatedObject(
                pairingVC,
                "dismissalObserver",
                observer,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )

            pairingVC.presentationController?.delegate = observer
            topVC.present(pairingVC, animated: true)
        } else {
            // Pre-iOS 26: pairing not required, return true.
            result(true)
        }
    }
}

/// Observes dismissal of DDDevicePairingViewController and checks if pairing succeeded.
@available(iOS 26, *)
class PairingDismissalObserver: NSObject, UIAdaptivePresentationControllerDelegate {
    private let sessionManager: WifiAwareSessionManagerCompat
    private var onComplete: ((Bool) -> Void)?

    init(
        pairingVC: DDDevicePairingViewController,
        sessionManager: WifiAwareSessionManagerCompat,
        onComplete: @escaping (Bool) -> Void
    ) {
        self.sessionManager = sessionManager
        self.onComplete = onComplete
        super.init()
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        // After dismissal, check if paired devices now exist.
        Task { @MainActor in
            var hasPaired = false
            for try await devices in WAPairedDevice.allDevices {
                hasPaired = !devices.isEmpty
                break
            }
            NSLog("WiFiAwareP2P: Pairing sheet dismissed, hasPairedDevices=\(hasPaired)")
            self.onComplete?(hasPaired)
            self.onComplete = nil
        }
    }
}
