import Flutter
import Foundation
import Network
import WiFiAware

/// Manages data transfer connections between Wi-Fi Aware peers on iOS 26+.
///
/// Uses `NetworkConnection` for both small messages and large data transfers.
/// Connections are established to paired devices discovered via
/// `WifiAwareSessionManager`'s `NetworkBrowser`.
///
/// Data framing: Each message is sent with a 4-byte big-endian length header
/// followed by the payload, matching the Android side's framing protocol.
class DataTransferManager {

    // MARK: - Event handlers (set by plugin)

    var connectionsHandler: BufferedEventStreamHandler?
    var transferHandler: BufferedEventStreamHandler?
    var messagesHandler: BufferedEventStreamHandler?

    /// Reference to the session manager for endpoint lookup.
    var sessionManager: WifiAwareSessionManagerCompat?

    // MARK: - State

    /// Active NWConnections keyed by peerId.
    private var connections: [String: NWConnection] = [:]

    private let queue = DispatchQueue(
        label: "com.example.wifi_aware_p2p.transfer",
        qos: .userInitiated
    )

    // MARK: - Open / close connections

    func openConnection(peerId: String, result: @escaping FlutterResult) {
        guard #available(iOS 26, *) else {
            result(FlutterError(
                code: "NOT_SUPPORTED",
                message: "Wi-Fi Aware requires iOS 26 or later",
                details: nil
            ))
            return
        }

        // For Wi-Fi Aware on iOS, connections are established through the
        // NetworkListener/NetworkBrowser flow. The openConnection method
        // creates a TCP connection to the peer's endpoint.
        if let existing = connections[peerId] {
            existing.cancel()
            connections.removeValue(forKey: peerId)
        }

        // Create a TCP connection — the actual Wi-Fi Aware transport is
        // negotiated by the framework when using WAEndpoint.
        let endpoint = NWEndpoint.service(
            name: peerId,
            type: "_wifiaware._tcp",
            domain: "local.",
            interface: nil
        )
        let connection = NWConnection(to: endpoint, using: .tcp)

        connection.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                switch state {
                case .ready:
                    self?.startReceiving(peerId: peerId, connection: connection)
                    result(nil)
                case .failed(let error):
                    self?.connections.removeValue(forKey: peerId)
                    result(FlutterError(
                        code: "CONNECTION_ERROR",
                        message: "Connection failed: \(error.localizedDescription)",
                        details: nil
                    ))
                case .cancelled:
                    self?.connections.removeValue(forKey: peerId)
                default:
                    break
                }
            }
        }

        connections[peerId] = connection
        connection.start(queue: queue)
    }

    func closeConnection(peerId: String, result: @escaping FlutterResult) {
        if let connection = connections.removeValue(forKey: peerId) {
            connection.cancel()
        }
        result(nil)
    }

    func closeAll() {
        for (_, connection) in connections {
            connection.cancel()
        }
        connections.removeAll()
    }

    // MARK: - Send small message

    /// Sends a small message to a peer over an existing connection.
    func sendSmallMessage(
        peerId: String,
        data: FlutterStandardTypedData,
        result: @escaping FlutterResult
    ) {
        guard let connection = findConnection(for: peerId) else {
            result(FlutterError(
                code: "CONNECTION_ERROR",
                message: "No active connection to peer \(peerId). Open a connection first.",
                details: nil
            ))
            return
        }

        sendFramed(data: data.data, over: connection) { error in
            DispatchQueue.main.async {
                if let error = error {
                    result(FlutterError(
                        code: "SESSION_ERROR",
                        message: "Failed to send message: \(error.localizedDescription)",
                        details: nil
                    ))
                } else {
                    result(nil)
                }
            }
        }
    }

    // MARK: - Send data (one-shot)

    func sendData(
        peerId: String,
        data: FlutterStandardTypedData,
        result: @escaping FlutterResult
    ) {
        guard let connection = findConnection(for: peerId) else {
            result(FlutterError(
                code: "CONNECTION_ERROR",
                message: "No active connection to peer \(peerId)",
                details: nil
            ))
            return
        }

        sendFramed(data: data.data, over: connection) { error in
            DispatchQueue.main.async {
                if let error = error {
                    result(FlutterError(
                        code: "TRANSFER_ERROR",
                        message: "Failed to send data: \(error.localizedDescription)",
                        details: nil
                    ))
                } else {
                    result(nil)
                }
            }
        }
    }

    // MARK: - Send streamed data (chunked with progress)

    func sendStreamData(
        peerId: String,
        data: FlutterStandardTypedData,
        chunkSize: Int,
        result: @escaping FlutterResult
    ) {
        guard let connection = findConnection(for: peerId) else {
            result(FlutterError(
                code: "CONNECTION_ERROR",
                message: "No active connection to peer \(peerId)",
                details: nil
            ))
            return
        }

        let payload = data.data
        let totalBytes = payload.count

        // Send total size header first (4 bytes big-endian).
        var sizeHeader = Data(count: 4)
        sizeHeader[0] = UInt8((totalBytes >> 24) & 0xFF)
        sizeHeader[1] = UInt8((totalBytes >> 16) & 0xFF)
        sizeHeader[2] = UInt8((totalBytes >> 8) & 0xFF)
        sizeHeader[3] = UInt8(totalBytes & 0xFF)

        connection.send(content: sizeHeader, completion: .contentProcessed { [weak self] error in
            if let error = error {
                DispatchQueue.main.async {
                    result(FlutterError(
                        code: "TRANSFER_ERROR",
                        message: "Failed to send size header: \(error.localizedDescription)",
                        details: nil
                    ))
                }
                return
            }

            self?.sendChunks(
                data: payload,
                offset: 0,
                chunkSize: chunkSize,
                totalBytes: totalBytes,
                peerId: peerId,
                connection: connection,
                result: result
            )
        })
    }

    // MARK: - Private helpers

    private func findConnection(for peerId: String) -> NWConnection? {
        if let conn = connections[peerId], conn.state == .ready {
            return conn
        }
        // Check session manager's active connections for incoming connections.
        if #available(iOS 26, *), let manager = sessionManager {
            // TODO: Bridge session manager connections when available.
        }
        return nil
    }

    /// Sends data with a 4-byte big-endian length header.
    private func sendFramed(
        data: Data,
        over connection: NWConnection,
        completion: @escaping (NWError?) -> Void
    ) {
        let totalBytes = data.count

        var framed = Data(count: 4 + totalBytes)
        framed[0] = UInt8((totalBytes >> 24) & 0xFF)
        framed[1] = UInt8((totalBytes >> 16) & 0xFF)
        framed[2] = UInt8((totalBytes >> 8) & 0xFF)
        framed[3] = UInt8(totalBytes & 0xFF)
        framed.replaceSubrange(4..<(4 + totalBytes), with: data)

        connection.send(content: framed, completion: .contentProcessed { error in
            completion(error)
        })
    }

    /// Recursively sends chunks of data with progress reporting.
    private func sendChunks(
        data: Data,
        offset: Int,
        chunkSize: Int,
        totalBytes: Int,
        peerId: String,
        connection: NWConnection,
        result: @escaping FlutterResult
    ) {
        guard offset < totalBytes else {
            DispatchQueue.main.async { [weak self] in
                self?.transferHandler?.send(event: [
                    "peerId": peerId,
                    "type": "send",
                    "progress": 1.0,
                ] as [String: Any])
                result(nil)
            }
            return
        }

        let end = min(offset + chunkSize, totalBytes)
        let chunk = data.subdata(in: offset..<end)

        connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
            if let error = error {
                DispatchQueue.main.async {
                    result(FlutterError(
                        code: "TRANSFER_ERROR",
                        message: "Failed to send chunk: \(error.localizedDescription)",
                        details: nil
                    ))
                }
                return
            }

            let progress = Double(end) / Double(totalBytes)
            DispatchQueue.main.async {
                self?.transferHandler?.send(event: [
                    "peerId": peerId,
                    "type": "send",
                    "progress": progress,
                ] as [String: Any])
            }

            self?.sendChunks(
                data: data,
                offset: end,
                chunkSize: chunkSize,
                totalBytes: totalBytes,
                peerId: peerId,
                connection: connection,
                result: result
            )
        })
    }

    /// Starts receiving framed messages on a connection.
    private func startReceiving(peerId: String, connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, isComplete, error in
            if let error = error {
                NSLog("WiFiAwareP2P: receive error for \(peerId): \(error)")
                return
            }

            guard let headerData = data, headerData.count == 4 else {
                if isComplete { return }
                self?.startReceiving(peerId: peerId, connection: connection)
                return
            }

            let totalBytes = Int(headerData[0]) << 24
                | Int(headerData[1]) << 16
                | Int(headerData[2]) << 8
                | Int(headerData[3])

            self?.receivePayload(
                peerId: peerId,
                connection: connection,
                totalBytes: totalBytes,
                received: Data(),
                isMessage: totalBytes <= 255
            )
        }
    }

    /// Receives payload bytes with progress reporting.
    private func receivePayload(
        peerId: String,
        connection: NWConnection,
        totalBytes: Int,
        received: Data,
        isMessage: Bool
    ) {
        let remaining = totalBytes - received.count
        guard remaining > 0 else {
            let bytes = FlutterStandardTypedData(bytes: received)

            DispatchQueue.main.async { [weak self] in
                if isMessage {
                    self?.messagesHandler?.send(event: [
                        "peerId": peerId,
                        "data": bytes,
                        "receivedAt": Int(Date().timeIntervalSince1970 * 1000),
                    ] as [String: Any])
                } else {
                    self?.transferHandler?.send(event: [
                        "peerId": peerId,
                        "type": "receive",
                        "bytesTransferred": totalBytes,
                        "totalBytes": totalBytes,
                        "data": bytes,
                    ] as [String: Any])
                }
            }

            startReceiving(peerId: peerId, connection: connection)
            return
        }

        let readSize = min(remaining, 65536)
        connection.receive(minimumIncompleteLength: 1, maximumLength: readSize) { [weak self] data, _, isComplete, error in
            if let error = error {
                NSLog("WiFiAwareP2P: receive payload error: \(error)")
                return
            }

            guard let chunk = data else {
                if isComplete { return }
                self?.receivePayload(
                    peerId: peerId,
                    connection: connection,
                    totalBytes: totalBytes,
                    received: received,
                    isMessage: isMessage
                )
                return
            }

            var updated = received
            updated.append(chunk)

            if !isMessage {
                DispatchQueue.main.async {
                    self?.transferHandler?.send(event: [
                        "peerId": peerId,
                        "type": "receive",
                        "bytesTransferred": updated.count,
                        "totalBytes": totalBytes,
                    ] as [String: Any])
                }
            }

            self?.receivePayload(
                peerId: peerId,
                connection: connection,
                totalBytes: totalBytes,
                received: updated,
                isMessage: isMessage
            )
        }
    }
}
