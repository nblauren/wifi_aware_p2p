package com.example.wifi_aware_p2p

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * A thread-safe EventChannel.StreamHandler that buffers events when no
 * listener is attached, and replays them once a listener connects.
 */
class BufferedEventChannelHandler : EventChannel.StreamHandler {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private val buffer = mutableListOf<Any>()
    private val errorBuffer = mutableListOf<ErrorEvent>()
    private val lock = Any()

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        synchronized(lock) {
            eventSink = events
            // Replay buffered events.
            for (event in buffer) {
                events?.success(event)
            }
            buffer.clear()
            for (error in errorBuffer) {
                events?.error(error.code, error.message, error.details)
            }
            errorBuffer.clear()
        }
    }

    override fun onCancel(arguments: Any?) {
        synchronized(lock) {
            eventSink = null
        }
    }

    /**
     * Send an event to the listener, or buffer it if no listener is attached.
     * Marshals to the main thread if called from a background thread.
     */
    fun send(event: Any) {
        mainHandler.post {
            synchronized(lock) {
                val sink = eventSink
                if (sink != null) {
                    sink.success(event)
                } else {
                    buffer.add(event)
                }
            }
        }
    }

    /**
     * Send an error to the listener, or buffer it if no listener is attached.
     * Marshals to the main thread if called from a background thread.
     */
    fun sendError(code: String, message: String?, details: Any? = null) {
        mainHandler.post {
            synchronized(lock) {
                val sink = eventSink
                if (sink != null) {
                    sink.error(code, message, details)
                } else {
                    errorBuffer.add(ErrorEvent(code, message, details))
                }
            }
        }
    }

    private data class ErrorEvent(
        val code: String,
        val message: String?,
        val details: Any?,
    )
}
