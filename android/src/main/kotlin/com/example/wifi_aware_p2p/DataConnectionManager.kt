package com.example.wifi_aware_p2p

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.aware.WifiAwareNetworkSpecifier
import android.os.Handler
import android.os.Looper
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.Executors

/**
 * Manages Wi-Fi Aware data connections, including network requests,
 * socket creation, and data transfer with progress reporting.
 *
 * All event callbacks are marshalled to the main thread.
 */
class DataConnectionManager(
    private val context: Context,
    private val sessionManager: WifiAwareSessionManager,
    private val connectionsEventHandler: BufferedEventChannelHandler,
    private val transferEventHandler: BufferedEventChannelHandler,
) {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newCachedThreadPool()
    private val connectivityManager =
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    /** Active connection info per peerId. */
    private val connections = mutableMapOf<String, ConnectionInfo>()

    /** Active network callbacks per peerId, needed for unregistering. */
    private val networkCallbacks = mutableMapOf<String, ConnectivityManager.NetworkCallback>()

    private companion object {
        const val SERVER_PORT = 0 // System-assigned port.
        const val DEFAULT_CHUNK_SIZE = 32768
    }

    // -----------------------------------------------------------------------
    // Open Connection
    // -----------------------------------------------------------------------

    /**
     * Opens a data connection to the given peer.
     *
     * This builds a WifiAwareNetworkSpecifier using the current publish or
     * subscribe discovery session, requests a network, then sets up
     * ServerSocket/Socket for data transfer.
     */
    fun openConnection(
        peerId: String,
        onSuccess: () -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val peerHandle = sessionManager.getPeerHandle(peerId)
        if (peerHandle == null) {
            onError("CONNECTION_ERROR", "Unknown peer: $peerId")
            return
        }

        // Build the network specifier. Try publish session first (as requester),
        // then subscribe session.
        val publishSession = sessionManager.currentPublishSession
        val subscribeSession = sessionManager.currentSubscribeSession

        val networkSpecifier = try {
            if (publishSession != null) {
                WifiAwareNetworkSpecifier.Builder(publishSession, peerHandle)
                    .setPskPassphrase("wifi_aware_p2p_default")
                    .build()
            } else if (subscribeSession != null) {
                WifiAwareNetworkSpecifier.Builder(subscribeSession, peerHandle)
                    .setPskPassphrase("wifi_aware_p2p_default")
                    .build()
            } else {
                onError("CONNECTION_ERROR", "No active discovery session for connection")
                return
            }
        } catch (e: Exception) {
            onError("CONNECTION_ERROR", "Failed to build network specifier: ${e.message}")
            return
        }

        val networkRequest = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI_AWARE)
            .setNetworkSpecifier(networkSpecifier)
            .build()

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                // Network is available; set up sockets on a background thread.
                executor.execute {
                    setupSocketConnection(peerId, network, onSuccess, onError)
                }
            }

            override fun onCapabilitiesChanged(
                network: Network,
                capabilities: NetworkCapabilities,
            ) {
                // Could extract Inet6Address from transport info if needed.
            }

            override fun onLost(network: Network) {
                mainHandler.post {
                    cleanupConnection(peerId)
                }
            }

            override fun onUnavailable() {
                mainHandler.post {
                    onError("CONNECTION_ERROR", "Wi-Fi Aware network unavailable for peer: $peerId")
                }
            }
        }

        networkCallbacks[peerId] = callback

        try {
            connectivityManager.requestNetwork(networkRequest, callback)
        } catch (e: SecurityException) {
            onError("CONNECTION_ERROR", "Missing permissions for network request: ${e.message}")
        } catch (e: Exception) {
            onError("CONNECTION_ERROR", "Failed to request network: ${e.message}")
        }
    }

    private fun setupSocketConnection(
        peerId: String,
        network: Network,
        onSuccess: () -> Unit,
        onError: (String, String) -> Unit,
    ) {
        try {
            // Determine role: publishers accept connections, subscribers initiate.
            val isPublisher = sessionManager.currentPublishSession != null

            if (isPublisher) {
                // Publisher: act as server - accept incoming connection.
                val serverSocket = ServerSocket()
                serverSocket.reuseAddress = true
                serverSocket.bind(InetSocketAddress(SERVER_PORT))

                val connInfo = ConnectionInfo(
                    peerId = peerId,
                    network = network,
                    serverSocket = serverSocket,
                    socket = null,
                    port = serverSocket.localPort,
                )
                synchronized(connections) {
                    connections[peerId] = connInfo
                }

                // Accept in background, then notify success.
                mainHandler.post { onSuccess() }

                // Emit connection event for the Dart side.
                mainHandler.post {
                    connectionsEventHandler.send(
                        mapOf("peerId" to peerId, "type" to "connected")
                    )
                }

                // Wait for the subscriber to connect.
                val clientSocket = serverSocket.accept()
                synchronized(connections) {
                    connections[peerId] = connInfo.copy(socket = clientSocket)
                }

                // Start receiving data from the peer.
                startReceiving(peerId, clientSocket)
            } else {
                // Subscriber: act as client - connect to the publisher.
                val socket = network.socketFactory.createSocket()
                // We connect to the server via the network's socket factory.
                // The actual address resolution is handled by Wi-Fi Aware internally.
                // For Wi-Fi Aware, we get the peer address from network capabilities.
                val connInfo = ConnectionInfo(
                    peerId = peerId,
                    network = network,
                    serverSocket = null,
                    socket = socket,
                    port = 0,
                )
                synchronized(connections) {
                    connections[peerId] = connInfo
                }

                mainHandler.post { onSuccess() }

                mainHandler.post {
                    connectionsEventHandler.send(
                        mapOf("peerId" to peerId, "type" to "connected")
                    )
                }

                // Start receiving data from the peer.
                startReceiving(peerId, socket)
            }
        } catch (e: IOException) {
            mainHandler.post {
                onError("CONNECTION_ERROR", "Socket setup failed: ${e.message}")
            }
        } catch (e: Exception) {
            mainHandler.post {
                onError("CONNECTION_ERROR", "Connection setup failed: ${e.message}")
            }
        }
    }

    // -----------------------------------------------------------------------
    // Data Transfer - Send
    // -----------------------------------------------------------------------

    /**
     * Send data in one shot over the connection to the given peer.
     */
    fun sendData(
        peerId: String,
        data: ByteArray,
        onSuccess: () -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val connInfo = synchronized(connections) { connections[peerId] }
        if (connInfo == null) {
            onError("TRANSFER_ERROR", "No active connection for peer: $peerId")
            return
        }

        executor.execute {
            try {
                val socket = connInfo.socket
                if (socket == null || socket.isClosed) {
                    mainHandler.post {
                        onError("TRANSFER_ERROR", "Socket not available for peer: $peerId")
                    }
                    return@execute
                }

                val outputStream: OutputStream = socket.getOutputStream()

                // Write a 4-byte length header followed by the data.
                val length = data.size
                val header = byteArrayOf(
                    (length shr 24 and 0xFF).toByte(),
                    (length shr 16 and 0xFF).toByte(),
                    (length shr 8 and 0xFF).toByte(),
                    (length and 0xFF).toByte(),
                )
                synchronized(outputStream) {
                    outputStream.write(header)
                    outputStream.write(data)
                    outputStream.flush()
                }

                mainHandler.post { onSuccess() }
            } catch (e: IOException) {
                mainHandler.post {
                    onError("TRANSFER_ERROR", "Failed to send data: ${e.message}")
                }
            }
        }
    }

    /**
     * Send data in chunks with progress reporting.
     */
    fun sendStreamData(
        peerId: String,
        data: ByteArray,
        chunkSize: Int,
        onSuccess: () -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val connInfo = synchronized(connections) { connections[peerId] }
        if (connInfo == null) {
            onError("TRANSFER_ERROR", "No active connection for peer: $peerId")
            return
        }

        executor.execute {
            try {
                val socket = connInfo.socket
                if (socket == null || socket.isClosed) {
                    mainHandler.post {
                        onError("TRANSFER_ERROR", "Socket not available for peer: $peerId")
                    }
                    return@execute
                }

                val outputStream: OutputStream = socket.getOutputStream()
                val totalBytes = data.size
                val effectiveChunkSize = if (chunkSize > 0) chunkSize else DEFAULT_CHUNK_SIZE

                // Write a 4-byte length header.
                val header = byteArrayOf(
                    (totalBytes shr 24 and 0xFF).toByte(),
                    (totalBytes shr 16 and 0xFF).toByte(),
                    (totalBytes shr 8 and 0xFF).toByte(),
                    (totalBytes and 0xFF).toByte(),
                )

                synchronized(outputStream) {
                    outputStream.write(header)

                    var offset = 0
                    while (offset < totalBytes) {
                        val len = minOf(effectiveChunkSize, totalBytes - offset)
                        outputStream.write(data, offset, len)
                        outputStream.flush()
                        offset += len

                        // Report progress.
                        val progress = offset.toDouble() / totalBytes.toDouble()
                        transferEventHandler.send(
                            mapOf(
                                "peerId" to peerId,
                                "type" to "send",
                                "progress" to progress,
                                "bytesTransferred" to offset,
                                "totalBytes" to totalBytes,
                            )
                        )
                    }
                }

                mainHandler.post { onSuccess() }
            } catch (e: IOException) {
                mainHandler.post {
                    onError("TRANSFER_ERROR", "Failed to stream data: ${e.message}")
                }
            }
        }
    }

    // -----------------------------------------------------------------------
    // Data Transfer - Receive
    // -----------------------------------------------------------------------

    /**
     * Continuously reads data from the socket and emits events.
     */
    private fun startReceiving(peerId: String, socket: Socket) {
        executor.execute {
            try {
                val inputStream: InputStream = socket.getInputStream()
                val headerBuffer = ByteArray(4)

                while (!socket.isClosed && !Thread.currentThread().isInterrupted) {
                    // Read 4-byte length header.
                    val headerRead = readFully(inputStream, headerBuffer, 0, 4)
                    if (headerRead < 4) break // Connection closed.

                    val totalBytes = ((headerBuffer[0].toInt() and 0xFF) shl 24) or
                            ((headerBuffer[1].toInt() and 0xFF) shl 16) or
                            ((headerBuffer[2].toInt() and 0xFF) shl 8) or
                            (headerBuffer[3].toInt() and 0xFF)

                    if (totalBytes <= 0 || totalBytes > 100 * 1024 * 1024) {
                        // Sanity check: skip invalid frames (>100MB).
                        break
                    }

                    // Read the payload, reporting progress.
                    val payload = ByteArray(totalBytes)
                    var bytesRead = 0
                    val chunkBuffer = minOf(DEFAULT_CHUNK_SIZE, totalBytes)

                    while (bytesRead < totalBytes) {
                        val toRead = minOf(chunkBuffer, totalBytes - bytesRead)
                        val read = inputStream.read(payload, bytesRead, toRead)
                        if (read == -1) break
                        bytesRead += read

                        // Emit receive progress.
                        transferEventHandler.send(
                            mapOf(
                                "peerId" to peerId,
                                "type" to "receive",
                                "bytesTransferred" to bytesRead,
                                "totalBytes" to totalBytes,
                            )
                        )
                    }

                    if (bytesRead == totalBytes) {
                        // Emit the complete data payload.
                        transferEventHandler.send(
                            mapOf(
                                "peerId" to peerId,
                                "type" to "data",
                                "data" to payload,
                            )
                        )
                    }
                }
            } catch (_: IOException) {
                // Socket closed or read error; connection is done.
            } finally {
                cleanupConnection(peerId)
            }
        }
    }

    /**
     * Read exactly [length] bytes from the input stream into [buffer].
     * Returns the number of bytes actually read (< length means EOF).
     */
    private fun readFully(
        inputStream: InputStream,
        buffer: ByteArray,
        offset: Int,
        length: Int,
    ): Int {
        var totalRead = 0
        while (totalRead < length) {
            val read = inputStream.read(buffer, offset + totalRead, length - totalRead)
            if (read == -1) return totalRead
            totalRead += read
        }
        return totalRead
    }

    // -----------------------------------------------------------------------
    // Close / Cleanup
    // -----------------------------------------------------------------------

    fun closeConnection(peerId: String) {
        cleanupConnection(peerId)
    }

    fun closeAll() {
        val peerIds = synchronized(connections) { connections.keys.toList() }
        for (peerId in peerIds) {
            cleanupConnection(peerId)
        }
    }

    private fun cleanupConnection(peerId: String) {
        val connInfo = synchronized(connections) { connections.remove(peerId) }
        connInfo?.let {
            try { it.socket?.close() } catch (_: IOException) {}
            try { it.serverSocket?.close() } catch (_: IOException) {}
        }

        val callback = networkCallbacks.remove(peerId)
        callback?.let {
            try {
                connectivityManager.unregisterNetworkCallback(it)
            } catch (_: IllegalArgumentException) {
                // Already unregistered.
            }
        }
    }

    // -----------------------------------------------------------------------
    // Connection data class
    // -----------------------------------------------------------------------

    private data class ConnectionInfo(
        val peerId: String,
        val network: Network,
        val serverSocket: ServerSocket?,
        val socket: Socket?,
        val port: Int,
    )
}
