package com.example.wifi_aware_p2p

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.annotation.NonNull
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

/**
 * Main Flutter plugin class for Wi-Fi Aware P2P.
 *
 * Registers method and event channels, delegates to [WifiAwareSessionManager]
 * and [DataConnectionManager] for native operations.
 */
class WifiAwareP2pPlugin : FlutterPlugin, MethodCallHandler {

    private lateinit var methodChannel: MethodChannel
    private lateinit var availabilityChannel: EventChannel
    private lateinit var discoveryChannel: EventChannel
    private lateinit var messagesChannel: EventChannel
    private lateinit var connectionsChannel: EventChannel
    private lateinit var transferChannel: EventChannel

    private lateinit var availabilityHandler: BufferedEventChannelHandler
    private lateinit var discoveryHandler: BufferedEventChannelHandler
    private lateinit var messagesHandler: BufferedEventChannelHandler
    private lateinit var connectionsHandler: BufferedEventChannelHandler
    private lateinit var transferHandler: BufferedEventChannelHandler

    private lateinit var sessionManager: WifiAwareSessionManager
    private lateinit var connectionManager: DataConnectionManager

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
        val context: Context = binding.applicationContext

        // Create event channel handlers.
        availabilityHandler = BufferedEventChannelHandler()
        discoveryHandler = BufferedEventChannelHandler()
        messagesHandler = BufferedEventChannelHandler()
        connectionsHandler = BufferedEventChannelHandler()
        transferHandler = BufferedEventChannelHandler()

        // Create managers.
        sessionManager = WifiAwareSessionManager(
            context = context,
            discoveryEventHandler = discoveryHandler,
            messagesEventHandler = messagesHandler,
            availabilityEventHandler = availabilityHandler,
        )
        connectionManager = DataConnectionManager(
            context = context,
            sessionManager = sessionManager,
            connectionsEventHandler = connectionsHandler,
            transferEventHandler = transferHandler,
        )

        // Set up method channel.
        methodChannel = MethodChannel(binding.binaryMessenger, "wifi_aware_p2p/methods")
        methodChannel.setMethodCallHandler(this)

        // Set up event channels.
        availabilityChannel = EventChannel(binding.binaryMessenger, "wifi_aware_p2p/availability")
        availabilityChannel.setStreamHandler(availabilityHandler)

        discoveryChannel = EventChannel(binding.binaryMessenger, "wifi_aware_p2p/discovery")
        discoveryChannel.setStreamHandler(discoveryHandler)

        messagesChannel = EventChannel(binding.binaryMessenger, "wifi_aware_p2p/messages")
        messagesChannel.setStreamHandler(messagesHandler)

        connectionsChannel = EventChannel(binding.binaryMessenger, "wifi_aware_p2p/connections")
        connectionsChannel.setStreamHandler(connectionsHandler)

        transferChannel = EventChannel(binding.binaryMessenger, "wifi_aware_p2p/transfer")
        transferChannel.setStreamHandler(transferHandler)

        // Register availability broadcast receiver.
        sessionManager.registerAvailabilityCallback()
    }

    override fun onDetachedFromEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel.setMethodCallHandler(null)
        availabilityChannel.setStreamHandler(null)
        discoveryChannel.setStreamHandler(null)
        messagesChannel.setStreamHandler(null)
        connectionsChannel.setStreamHandler(null)
        transferChannel.setStreamHandler(null)

        connectionManager.closeAll()
        sessionManager.closeSession()
    }

    override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: Result) {
        when (call.method) {
            "isSupported" -> handleIsSupported(result)
            "isAvailable" -> handleIsAvailable(result)
            "startSession" -> handleStartSession(result)
            "publish" -> handlePublish(call, result)
            "subscribe" -> handleSubscribe(call, result)
            "sendMessage" -> handleSendMessage(call, result)
            "openConnection" -> handleOpenConnection(call, result)
            "sendData" -> handleSendData(call, result)
            "sendStreamData" -> handleSendStreamData(call, result)
            "updateServiceInfo" -> handleUpdateServiceInfo(call, result)
            "stopPublish" -> handleStopPublish(result)
            "stopSubscribe" -> handleStopSubscribe(result)
            "closeConnection" -> handleCloseConnection(call, result)
            "closeSession" -> handleCloseSession(result)
            else -> result.notImplemented()
        }
    }

    // -----------------------------------------------------------------------
    // Method Handlers
    // -----------------------------------------------------------------------

    private fun handleIsSupported(result: Result) {
        result.success(sessionManager.isSupported())
    }

    private fun handleIsAvailable(result: Result) {
        result.success(sessionManager.isAvailable())
    }

    private fun handleStartSession(result: Result) {
        sessionManager.startSession(
            onSuccess = { result.success(null) },
            onError = { code, message -> result.error(code, message, null) },
        )
    }

    private fun handlePublish(call: MethodCall, result: Result) {
        val serviceName = call.argument<String>("serviceName")
        if (serviceName == null) {
            result.error("SESSION_ERROR", "serviceName is required", null)
            return
        }

        val serviceInfo = call.argument<Map<String, String>>("serviceInfo")
        val publishType = call.argument<String>("type") ?: "unsolicited"

        sessionManager.publish(
            serviceName = serviceName,
            serviceInfo = serviceInfo,
            publishType = publishType,
            onSuccess = { result.success(null) },
            onError = { code, message -> result.error(code, message, null) },
        )
    }

    private fun handleSubscribe(call: MethodCall, result: Result) {
        val serviceName = call.argument<String>("serviceName")
        if (serviceName == null) {
            result.error("SESSION_ERROR", "serviceName is required", null)
            return
        }

        val subscribeType = call.argument<String>("type") ?: "passive"

        sessionManager.subscribe(
            serviceName = serviceName,
            subscribeType = subscribeType,
            onSuccess = { result.success(null) },
            onError = { code, message -> result.error(code, message, null) },
        )
    }

    private fun handleSendMessage(call: MethodCall, result: Result) {
        val peerId = call.argument<String>("peerId")
        if (peerId == null) {
            result.error("SESSION_ERROR", "peerId is required", null)
            return
        }

        val data = call.argument<ByteArray>("data")
        if (data == null) {
            result.error("SESSION_ERROR", "data is required", null)
            return
        }

        sessionManager.sendMessage(
            peerId = peerId,
            data = data,
            onSuccess = { result.success(null) },
            onError = { code, message -> result.error(code, message, null) },
        )
    }

    private fun handleOpenConnection(call: MethodCall, result: Result) {
        val peerId = call.argument<String>("peerId")
        if (peerId == null) {
            result.error("CONNECTION_ERROR", "peerId is required", null)
            return
        }

        connectionManager.openConnection(
            peerId = peerId,
            onSuccess = { result.success(null) },
            onError = { code, message -> result.error(code, message, null) },
        )
    }

    private fun handleSendData(call: MethodCall, result: Result) {
        val peerId = call.argument<String>("peerId")
        if (peerId == null) {
            result.error("TRANSFER_ERROR", "peerId is required", null)
            return
        }

        val data = call.argument<ByteArray>("data")
        if (data == null) {
            result.error("TRANSFER_ERROR", "data is required", null)
            return
        }

        connectionManager.sendData(
            peerId = peerId,
            data = data,
            onSuccess = { result.success(null) },
            onError = { code, message -> result.error(code, message, null) },
        )
    }

    private fun handleSendStreamData(call: MethodCall, result: Result) {
        val peerId = call.argument<String>("peerId")
        if (peerId == null) {
            result.error("TRANSFER_ERROR", "peerId is required", null)
            return
        }

        val data = call.argument<ByteArray>("data")
        if (data == null) {
            result.error("TRANSFER_ERROR", "data is required", null)
            return
        }

        val chunkSize = call.argument<Int>("chunkSize") ?: 32768

        connectionManager.sendStreamData(
            peerId = peerId,
            data = data,
            chunkSize = chunkSize,
            onSuccess = { result.success(null) },
            onError = { code, message -> result.error(code, message, null) },
        )
    }

    private fun handleUpdateServiceInfo(call: MethodCall, result: Result) {
        val serviceInfo = call.argument<Map<String, String>>("serviceInfo")
        if (serviceInfo == null) {
            result.error("SESSION_ERROR", "serviceInfo is required", null)
            return
        }

        sessionManager.updateServiceInfo(
            serviceInfo = serviceInfo,
            onSuccess = { result.success(null) },
            onError = { code, message -> result.error(code, message, null) },
        )
    }

    private fun handleStopPublish(result: Result) {
        sessionManager.stopPublish()
        result.success(null)
    }

    private fun handleStopSubscribe(result: Result) {
        sessionManager.stopSubscribe()
        result.success(null)
    }

    private fun handleCloseConnection(call: MethodCall, result: Result) {
        val peerId = call.argument<String>("peerId")
        if (peerId == null) {
            result.error("CONNECTION_ERROR", "peerId is required", null)
            return
        }

        connectionManager.closeConnection(peerId)
        result.success(null)
    }

    private fun handleCloseSession(result: Result) {
        connectionManager.closeAll()
        sessionManager.closeSession()
        result.success(null)
    }
}
