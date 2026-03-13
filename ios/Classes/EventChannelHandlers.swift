import Flutter
import Foundation

/// Thread-safe FlutterStreamHandler that buffers events when no listener
/// is attached.
///
/// Events sent while no Dart listener is active are stored in a buffer.
/// When a listener attaches via `onListen`, all buffered events are flushed
/// to the new sink. All event delivery is dispatched to the main thread.
class BufferedEventStreamHandler: NSObject, FlutterStreamHandler {

    private var eventSink: FlutterEventSink?
    private var buffer: [Any] = []
    private let lock = NSLock()

    /// Sends an event to the Dart listener, or buffers it if no listener
    /// is attached.
    func send(event: Any) {
        lock.lock()
        defer { lock.unlock() }

        if let sink = eventSink {
            DispatchQueue.main.async {
                sink(event)
            }
        } else {
            buffer.append(event)
        }
    }

    /// Sends an error to the Dart listener.
    func sendError(code: String, message: String?, details: Any?) {
        lock.lock()
        defer { lock.unlock() }

        let error = FlutterError(code: code, message: message, details: details)
        if let sink = eventSink {
            DispatchQueue.main.async {
                sink(error)
            }
        } else {
            buffer.append(error)
        }
    }

    // MARK: - FlutterStreamHandler

    func onListen(
        withArguments arguments: Any?,
        eventSink events: @escaping FlutterEventSink
    ) -> FlutterError? {
        lock.lock()
        defer { lock.unlock() }

        eventSink = events

        // Flush buffered events.
        let pending = buffer
        buffer.removeAll()

        if !pending.isEmpty {
            DispatchQueue.main.async {
                for event in pending {
                    events(event)
                }
            }
        }

        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        lock.lock()
        defer { lock.unlock() }

        eventSink = nil
        return nil
    }
}
