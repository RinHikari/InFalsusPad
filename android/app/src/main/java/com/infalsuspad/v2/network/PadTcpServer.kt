package com.infalsuspad.v2.network

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.OutputStream
import java.net.Inet4Address
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

data class ServerUiState(
    val isListening: Boolean = false,
    val isConnected: Boolean = false,
    val rttMs: Int = -1,
    val localIps: String = "检测中...",
    val clientAddress: String = ""
)

class PadTcpServer(private val port: Int = 23333) {
    companion object {
        private const val HEARTBEAT_INTERVAL_MS = 1000L
        private const val WATCHDOG_TIMEOUT_NS = 6_000_000_000L // 6000ms dead-link threshold
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val writeLock = Any()

    private var serverSocket: ServerSocket? = null
    @Volatile
    private var activeClient: Socket? = null
    @Volatile
    private var activeOut: OutputStream? = null
    private var heartbeatJob: Job? = null
    private var writerJob: Job? = null
    private var outboundQueue: Channel<ByteArray>? = null

    private val lastKeyMask = AtomicInteger(0)
    @Volatile
    private var lastSliderActive: Boolean = false
    private val lastPingNs = AtomicLong(0L)
    private val lastReceivedNs = AtomicLong(0L)

    private val _state = MutableStateFlow(ServerUiState())
    val state: StateFlow<ServerUiState> = _state.asStateFlow()

    fun start() {
        refreshLocalIps()
        scope.launch {
            stopSocketsOnly()
            try {
                val srv = ServerSocket().apply {
                    reuseAddress = true
                    bind(java.net.InetSocketAddress("0.0.0.0", port))
                }
                serverSocket = srv
                _state.value = _state.value.copy(isListening = true)

                while (isActive && !srv.isClosed) {
                    val client = try {
                        srv.accept()
                    } catch (_: Throwable) {
                        break
                    }
                    handleNewClient(client)
                }
            } catch (_: Throwable) {
                _state.value = _state.value.copy(isListening = false)
            }
        }
    }

    fun refreshLocalIps() {
        scope.launch {
            val ips = mutableListOf<String>()
            try {
                val interfaces = NetworkInterface.getNetworkInterfaces()
                while (interfaces != null && interfaces.hasMoreElements()) {
                    val nif = interfaces.nextElement()
                    if (!nif.isUp || nif.isLoopback) continue
                    val addrs = nif.inetAddresses
                    while (addrs.hasMoreElements()) {
                        val addr = addrs.nextElement()
                        if (addr is Inet4Address && !addr.isLoopbackAddress) {
                            val host = addr.hostAddress ?: continue
                            if (!host.startsWith("169.254.")) {
                                ips.add(host)
                            }
                        }
                    }
                }
            } catch (_: Throwable) {
                // Ignore
            }
            val label = if (ips.isEmpty()) "仅 USB 本地监听" else ips.take(2).joinToString(" / ")
            _state.value = _state.value.copy(localIps = label)
        }
    }

    private fun handleNewClient(socket: Socket) {
        detachClient(expected = null, notify = false)
        try {
            socket.tcpNoDelay = true
            socket.keepAlive = true
            socket.soTimeout = 0 // Never time out idle blocking reads; dead-link watchdog handles disconnects
        } catch (_: Throwable) {
            // Best effort
        }

        val outStream = try {
            socket.getOutputStream()
        } catch (_: Throwable) {
            try { socket.close() } catch (_: Throwable) {}
            return
        }

        val queue = Channel<ByteArray>(capacity = 256)
        activeClient = socket
        activeOut = outStream
        outboundQueue = queue
        lastPingNs.set(0L)
        lastReceivedNs.set(System.nanoTime())

        _state.value = _state.value.copy(
            isConnected = true,
            rttMs = -1,
            clientAddress = "${socket.inetAddress.hostAddress}:${socket.port}"
        )

        // Single serialized outbound writer prevents frame reordering under high-PPS touch input
        writerJob?.cancel()
        writerJob = scope.launch {
            try {
                for (packet in queue) {
                    if (activeClient !== socket) break
                    sendRaw(socket, packet)
                }
            } catch (_: Throwable) {
                // Closed
            }
        }

        // 1s heartbeat + 6s dead-link watchdog
        heartbeatJob?.cancel()
        heartbeatJob = scope.launch {
            while (isActive && activeClient === socket) {
                delay(HEARTBEAT_INTERVAL_MS)
                if (activeClient !== socket) break

                val now = System.nanoTime()
                val lastRx = lastReceivedNs.get()
                if (lastRx > 0L && now - lastRx >= WATCHDOG_TIMEOUT_NS) {
                    detachClient(expected = socket, notify = true)
                    break
                }

                lastPingNs.set(now)
                val flags = ProtocolPacket.FLAG_HEARTBEAT_PING or
                    (if (lastSliderActive) ProtocolPacket.FLAG_SLIDER_ACTIVE else 0)
                val frame = ProtocolPacket.encode(
                    keyMask = lastKeyMask.get(),
                    retriggerMask = 0,
                    flags = flags,
                    deltaX = 0f
                )
                queue.trySend(frame)
            }
        }

        // Read incoming pings/pongs from Windows host
        scope.launch {
            val readBuf = ByteArray(256)
            val accBuf = ByteArray(512)
            var accLen = 0

            try {
                val input = socket.getInputStream()
                while (isActive && activeClient === socket) {
                    val n = input.read(readBuf)
                    if (n <= 0) break

                    if (accLen + n > accBuf.size) accLen = 0
                    System.arraycopy(readBuf, 0, accBuf, accLen, n)
                    accLen += n

                    var offset = 0
                    while (accLen - offset >= ProtocolPacket.FRAME_SIZE) {
                        if (accBuf[offset] != ProtocolPacket.MAGIC_BYTE) {
                            offset++
                            continue
                        }

                        // Refresh watchdog on every valid 8-byte frame
                        val now = System.nanoTime()
                        lastReceivedNs.set(now)

                        val flags = accBuf[offset + 3].toInt() and 0xFF
                        if ((flags and ProtocolPacket.FLAG_HEARTBEAT_PING) != 0) {
                            if ((flags and ProtocolPacket.FLAG_HEARTBEAT_PONG) != 0) {
                                val sentNs = lastPingNs.getAndSet(0L)
                                if (sentNs > 0L) {
                                    val rtt = ((now - sentNs) / 1_000_000L).toInt()
                                    if (rtt in 0..5000) {
                                        _state.value = _state.value.copy(rttMs = rtt)
                                    }
                                }
                            } else {
                                // Windows host PING -> reply with strictly aligned 8-byte PONG (flags | 0x04)
                                val pong = ProtocolPacket.encode(
                                    keyMask = lastKeyMask.get(),
                                    retriggerMask = 0,
                                    flags = (flags or ProtocolPacket.FLAG_HEARTBEAT_PONG) and 0xFF,
                                    deltaX = 0f
                                )
                                queue.trySend(pong)
                            }
                        }
                        offset += ProtocolPacket.FRAME_SIZE
                    }

                    val rem = accLen - offset
                    if (rem > 0 && offset > 0) {
                        System.arraycopy(accBuf, offset, accBuf, 0, rem)
                    }
                    accLen = rem
                }
            } catch (_: Throwable) {
                // Socket closed
            } finally {
                detachClient(expected = socket, notify = true)
            }
        }
    }

    fun sendStateFrame(
        keyMask: Int,
        retriggerMask: Int,
        sliderActive: Boolean,
        deltaX: Float
    ) {
        lastKeyMask.set(keyMask)
        lastSliderActive = sliderActive

        val queue = outboundQueue ?: return
        val packet = ProtocolPacket.encode(
            keyMask = keyMask,
            retriggerMask = retriggerMask,
            flags = if (sliderActive) ProtocolPacket.FLAG_SLIDER_ACTIVE else 0,
            deltaX = deltaX
        )

        queue.trySend(packet)
    }

    private fun sendRaw(sock: Socket, bytes: ByteArray) {
        synchronized(writeLock) {
            if (activeClient !== sock) return
            try {
                activeOut?.write(bytes)
                activeOut?.flush()
            } catch (_: Throwable) {
                detachClient(expected = sock, notify = true)
            }
        }
    }

    private fun detachClient(expected: Socket?, notify: Boolean) {
        val old: Socket?
        synchronized(writeLock) {
            if (expected != null && activeClient !== expected) return

            heartbeatJob?.cancel()
            heartbeatJob = null
            writerJob?.cancel()
            writerJob = null
            outboundQueue?.close()
            outboundQueue = null

            lastPingNs.set(0L)
            lastReceivedNs.set(0L)

            old = activeClient
            activeClient = null
            activeOut = null
        }

        if (old != null) {
            try {
                old.close()
            } catch (_: Throwable) {
            }
        }

        if (notify && activeClient == null) {
            _state.value = _state.value.copy(
                isConnected = false,
                rttMs = -1,
                clientAddress = ""
            )
        }
    }

    private fun stopSocketsOnly() {
        detachClient(expected = null, notify = false)
        val srv = serverSocket
        serverSocket = null
        if (srv != null) {
            try {
                srv.close()
            } catch (_: Throwable) {
            }
        }
        _state.value = _state.value.copy(
            isListening = false,
            isConnected = false,
            rttMs = -1
        )
    }

    fun shutdown() {
        stopSocketsOnly()
        scope.cancel()
    }
}
