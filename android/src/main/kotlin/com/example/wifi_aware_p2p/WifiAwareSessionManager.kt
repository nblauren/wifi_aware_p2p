package com.example.wifi_aware_p2p

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.wifi.aware.*
import android.os.Handler
import android.os.Looper
import java.nio.charset.Charset

/**
 * Manages Wi-Fi Aware sessions, publish/subscribe discovery, and L2 messaging.
 *
 * All callbacks are marshalled to the main thread before being forwarded
 * to the plugin's event channel handlers.
 */
class WifiAwareSessionManager(
    private val context: Context,
    private val discoveryEventHandler: BufferedEventChannelHandler,
    private val messagesEventHandler: BufferedEventChannelHandler,
    private val availabilityEventHandler: BufferedEventChannelHandler,
) {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var wifiAwareManager: WifiAwareManager? = null
    private var wifiAwareSession: WifiAwareSession? = null
    private var publishSession: PublishDiscoverySession? = null
    private var subscribeSession: SubscribeDiscoverySession? = null
    private var availabilityReceiver: BroadcastReceiver? = null

    /** Map from peerId (String of PeerHandle hashCode) to PeerHandle. */
    private val peerHandles = mutableMapOf<String, PeerHandle>()

    /** The current publish service name, kept for connection building. */
    var currentPublishServiceName: String? = null
        private set

    /** Expose the publish session for DataConnectionManager to build network specifiers. */
    val currentPublishSession: PublishDiscoverySession?
        get() = publishSession

    /** Expose the subscribe session for DataConnectionManager to build network specifiers. */
    val currentSubscribeSession: SubscribeDiscoverySession?
        get() = subscribeSession

    /** Resolve a peerId string back to a PeerHandle. */
    fun getPeerHandle(peerId: String): PeerHandle? = peerHandles[peerId]

    // -----------------------------------------------------------------------
    // Support / Availability
    // -----------------------------------------------------------------------

    fun isSupported(): Boolean {
        return context.packageManager.hasSystemFeature("android.hardware.wifi.aware")
    }

    fun isAvailable(): Boolean {
        val manager = getManager() ?: return false
        return manager.isAvailable
    }

    fun registerAvailabilityCallback() {
        val manager = getManager() ?: return

        // Use a BroadcastReceiver for availability changes.
        val filter = IntentFilter(WifiAwareManager.ACTION_WIFI_AWARE_STATE_CHANGED)
        availabilityReceiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                val available = manager.isAvailable
                availabilityEventHandler.send(available)
            }
        }
        context.registerReceiver(availabilityReceiver, filter)
    }

    private fun unregisterAvailabilityCallback() {
        availabilityReceiver?.let {
            try {
                context.unregisterReceiver(it)
            } catch (_: IllegalArgumentException) {
                // Already unregistered.
            }
            availabilityReceiver = null
        }
    }

    // -----------------------------------------------------------------------
    // Session
    // -----------------------------------------------------------------------

    fun startSession(onSuccess: () -> Unit, onError: (String, String) -> Unit) {
        val manager = getManager()
        if (manager == null) {
            onError("NOT_SUPPORTED", "Wi-Fi Aware is not supported on this device")
            return
        }
        if (!manager.isAvailable) {
            onError("NOT_AVAILABLE", "Wi-Fi Aware is currently unavailable")
            return
        }

        manager.attach(object : AttachCallback() {
            override fun onAttached(session: WifiAwareSession) {
                mainHandler.post {
                    wifiAwareSession = session
                    onSuccess()
                }
            }

            override fun onAttachFailed() {
                mainHandler.post {
                    onError("SESSION_ERROR", "Failed to attach Wi-Fi Aware session")
                }
            }

            override fun onAwareSessionTerminated() {
                mainHandler.post {
                    wifiAwareSession = null
                    publishSession = null
                    subscribeSession = null
                    peerHandles.clear()
                }
            }
        }, mainHandler)
    }

    fun closeSession() {
        publishSession?.close()
        publishSession = null
        subscribeSession?.close()
        subscribeSession = null
        wifiAwareSession?.close()
        wifiAwareSession = null
        peerHandles.clear()
        currentPublishServiceName = null
        unregisterAvailabilityCallback()
    }

    // -----------------------------------------------------------------------
    // Publish
    // -----------------------------------------------------------------------

    fun publish(
        serviceName: String,
        serviceInfo: Map<String, String>?,
        publishType: String,
        onSuccess: () -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val session = wifiAwareSession
        if (session == null) {
            onError("SESSION_ERROR", "No active Wi-Fi Aware session")
            return
        }

        // Stop any existing publish.
        publishSession?.close()
        publishSession = null

        val type = when (publishType) {
            "solicited" -> PublishConfig.PUBLISH_TYPE_SOLICITED
            else -> PublishConfig.PUBLISH_TYPE_UNSOLICITED
        }

        val configBuilder = PublishConfig.Builder()
            .setServiceName(serviceName)
            .setPublishType(type)

        if (serviceInfo != null && serviceInfo.isNotEmpty()) {
            val infoString = serviceInfo.entries.joinToString(",") { "${it.key}=${it.value}" }
            configBuilder.setServiceSpecificInfo(infoString.toByteArray(Charset.forName("UTF-8")))
        }

        val config = configBuilder.build()

        session.publish(config, object : DiscoverySessionCallback() {
            override fun onPublishStarted(session: PublishDiscoverySession) {
                mainHandler.post {
                    publishSession = session
                    currentPublishServiceName = serviceName
                    onSuccess()
                }
            }

            override fun onSessionConfigFailed() {
                mainHandler.post {
                    onError("SESSION_ERROR", "Failed to start publish")
                }
            }

            override fun onServiceDiscovered(
                peerHandle: PeerHandle,
                serviceSpecificInfo: ByteArray?,
                matchFilter: MutableList<ByteArray>?,
            ) {
                mainHandler.post {
                    handleServiceDiscovered(peerHandle, serviceName, serviceSpecificInfo)
                }
            }

            override fun onServiceLost(peerHandle: PeerHandle, reason: Int) {
                mainHandler.post {
                    handleServiceLost(peerHandle)
                }
            }

            override fun onMessageReceived(peerHandle: PeerHandle, message: ByteArray?) {
                mainHandler.post {
                    handleMessageReceived(peerHandle, message)
                }
            }

            override fun onMessageSendSucceeded(messageId: Int) {
                // No-op; the method call already returned.
            }

            override fun onMessageSendFailed(messageId: Int) {
                // Message failures are handled at send time.
            }

            override fun onSessionTerminated() {
                mainHandler.post {
                    publishSession = null
                    currentPublishServiceName = null
                }
            }
        }, mainHandler)
    }

    fun stopPublish() {
        publishSession?.close()
        publishSession = null
        currentPublishServiceName = null
    }

    fun updateServiceInfo(
        serviceInfo: Map<String, String>,
        onSuccess: () -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val session = publishSession
        if (session == null) {
            onError("SESSION_ERROR", "No active publish session to update")
            return
        }

        val infoString = serviceInfo.entries.joinToString(",") { "${it.key}=${it.value}" }
        val config = PublishConfig.Builder()
            .setServiceName(currentPublishServiceName ?: "")
            .setServiceSpecificInfo(infoString.toByteArray(Charset.forName("UTF-8")))
            .build()

        session.updatePublish(config)
        onSuccess()
    }

    // -----------------------------------------------------------------------
    // Subscribe
    // -----------------------------------------------------------------------

    fun subscribe(
        serviceName: String,
        subscribeType: String,
        onSuccess: () -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val session = wifiAwareSession
        if (session == null) {
            onError("SESSION_ERROR", "No active Wi-Fi Aware session")
            return
        }

        // Stop any existing subscription.
        subscribeSession?.close()
        subscribeSession = null

        val type = when (subscribeType) {
            "active" -> SubscribeConfig.SUBSCRIBE_TYPE_ACTIVE
            else -> SubscribeConfig.SUBSCRIBE_TYPE_PASSIVE
        }

        val config = SubscribeConfig.Builder()
            .setServiceName(serviceName)
            .setSubscribeType(type)
            .build()

        session.subscribe(config, object : DiscoverySessionCallback() {
            override fun onSubscribeStarted(session: SubscribeDiscoverySession) {
                mainHandler.post {
                    subscribeSession = session
                    onSuccess()
                }
            }

            override fun onSessionConfigFailed() {
                mainHandler.post {
                    onError("SESSION_ERROR", "Failed to start subscribe")
                }
            }

            override fun onServiceDiscovered(
                peerHandle: PeerHandle,
                serviceSpecificInfo: ByteArray?,
                matchFilter: MutableList<ByteArray>?,
            ) {
                mainHandler.post {
                    handleServiceDiscovered(peerHandle, serviceName, serviceSpecificInfo)
                }
            }

            override fun onServiceLost(peerHandle: PeerHandle, reason: Int) {
                mainHandler.post {
                    handleServiceLost(peerHandle)
                }
            }

            override fun onMessageReceived(peerHandle: PeerHandle, message: ByteArray?) {
                mainHandler.post {
                    handleMessageReceived(peerHandle, message)
                }
            }

            override fun onMessageSendSucceeded(messageId: Int) {
                // No-op.
            }

            override fun onMessageSendFailed(messageId: Int) {
                // No-op.
            }

            override fun onSessionTerminated() {
                mainHandler.post {
                    subscribeSession = null
                }
            }
        }, mainHandler)
    }

    fun stopSubscribe() {
        subscribeSession?.close()
        subscribeSession = null
    }

    // -----------------------------------------------------------------------
    // L2 Messaging
    // -----------------------------------------------------------------------

    fun sendMessage(
        peerId: String,
        data: ByteArray,
        onSuccess: () -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val peerHandle = peerHandles[peerId]
        if (peerHandle == null) {
            onError("SESSION_ERROR", "Unknown peer: $peerId")
            return
        }

        // Use whichever discovery session is active.
        val discoverySession: DiscoverySession? = publishSession ?: subscribeSession
        if (discoverySession == null) {
            onError("SESSION_ERROR", "No active discovery session")
            return
        }

        val messageId = System.currentTimeMillis().toInt()
        discoverySession.sendMessage(peerHandle, messageId, data)
        // Wi-Fi Aware sendMessage is fire-and-forget from the API perspective;
        // success/failure comes via callbacks, but we resolve immediately.
        onSuccess()
    }

    // -----------------------------------------------------------------------
    // Private helpers
    // -----------------------------------------------------------------------

    private fun getManager(): WifiAwareManager? {
        if (wifiAwareManager == null) {
            wifiAwareManager = context.getSystemService(Context.WIFI_AWARE_SERVICE) as? WifiAwareManager
        }
        return wifiAwareManager
    }

    private fun handleServiceDiscovered(
        peerHandle: PeerHandle,
        serviceName: String,
        serviceSpecificInfo: ByteArray?,
    ) {
        val peerId = peerHandle.hashCode().toString()
        peerHandles[peerId] = peerHandle

        val serviceInfoMap: Map<String, String>? = parseServiceInfo(serviceSpecificInfo)

        val event = mutableMapOf<String, Any?>(
            "type" to "discovered",
            "peerId" to peerId,
            "serviceName" to serviceName,
            "discoveredAt" to System.currentTimeMillis(),
        )
        if (serviceInfoMap != null) {
            event["serviceInfo"] = serviceInfoMap
        }
        discoveryEventHandler.send(event)
    }

    private fun handleServiceLost(peerHandle: PeerHandle) {
        val peerId = peerHandle.hashCode().toString()
        val event = mapOf<String, Any>(
            "type" to "lost",
            "peerId" to peerId,
        )
        discoveryEventHandler.send(event)
        // Keep the peerHandle in the map; the peer may still be reachable for messaging.
    }

    private fun handleMessageReceived(peerHandle: PeerHandle, message: ByteArray?) {
        val peerId = peerHandle.hashCode().toString()
        peerHandles[peerId] = peerHandle

        val event = mapOf<String, Any?>(
            "peerId" to peerId,
            "data" to (message ?: ByteArray(0)),
            "receivedAt" to System.currentTimeMillis(),
        )
        messagesEventHandler.send(event)
    }

    /**
     * Parse service-specific info from "key=value,key2=value2" format.
     */
    private fun parseServiceInfo(data: ByteArray?): Map<String, String>? {
        if (data == null || data.isEmpty()) return null
        return try {
            val str = String(data, Charset.forName("UTF-8"))
            str.split(",").associate {
                val parts = it.split("=", limit = 2)
                if (parts.size == 2) parts[0] to parts[1]
                else parts[0] to ""
            }
        } catch (_: Exception) {
            null
        }
    }
}
