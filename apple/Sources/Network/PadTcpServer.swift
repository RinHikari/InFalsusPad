import Foundation
import Network
import Darwin

final class PadTcpServer: ObservableObject {
    static let defaultPort: UInt16 = 23333
    private static let heartbeatIntervalSec: Int = 1
    private static let watchdogTimeoutNs: UInt64 = 6_000_000_000 // 6000ms dead-link threshold

    @Published private(set) var isListening: Bool = false
    @Published private(set) var isConnected: Bool = false
    @Published private(set) var rttMs: Int = -1
    @Published private(set) var localIps: String = "检测中..."

    private let queue = DispatchQueue(label: "com.infalsuspad.tcpserver", qos: .userInteractive)
    private var listener: NWListener?
    private var activeConnection: NWConnection?
    private var heartbeatTimer: DispatchSourceTimer?

    // Always 0-indexed byte buffer (avoids Swift Data slice non-zero startIndex pitfalls)
    private var rxBuffer: [UInt8] = []
    private var lastKeyMask: UInt8 = 0
    private var lastSliderActive: Bool = false
    private var lastPingUptimeNs: UInt64 = 0
    private var lastReceivedUptimeNs: UInt64 = 0

    func start(port: UInt16 = defaultPort) {
        refreshLocalIps()
        queue.async { [weak self] in
            self?.startOnQueue(port: port)
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopOnQueue()
        }
    }

    func refreshLocalIps() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let ips = Self.queryLocalIPv4Addresses()
            let text = ips.isEmpty ? "仅 USB 本地监听" : ips.prefix(2).joined(separator: " / ")
            DispatchQueue.main.async {
                self?.localIps = text
            }
        }
    }

    func sendStateFrame(
        keyMask: UInt8,
        retriggerMask: UInt8,
        sliderActive: Bool,
        deltaX: Float
    ) {
        let packet = ProtocolPacket.encode(
            keyMask: keyMask,
            retriggerMask: retriggerMask,
            flags: sliderActive ? ProtocolPacket.flagSliderActive : 0,
            deltaX: deltaX
        )

        queue.async { [weak self] in
            guard let self = self else { return }
            self.lastKeyMask = keyMask
            self.lastSliderActive = sliderActive
            guard let conn = self.activeConnection else { return }
            self.sendPacket(packet, on: conn)
        }
    }

    private func startOnQueue(port: UInt16) {
        stopOnQueue()

        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.noDelay = true
        tcpOptions.enableKeepalive = true
        tcpOptions.keepaliveIdle = 10

        let params = NWParameters(tls: nil, tcp: tcpOptions)
        params.allowLocalEndpointReuse = true

        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let newListener = try NWListener(using: params, on: nwPort)
            newListener.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    switch state {
                    case .ready:
                        self?.isListening = true
                    case .failed, .cancelled:
                        self?.isListening = false
                    default:
                        break
                    }
                }
            }
            newListener.newConnectionHandler = { [weak self] conn in
                self?.acceptConnection(conn)
            }
            newListener.start(queue: queue)
            listener = newListener
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.isListening = false
            }
        }
    }

    private func acceptConnection(_ conn: NWConnection) {
        // Cleanly replace any prior connection without allowing the old connection's callbacks to cancel the new one
        detachClient(expected: nil, notify: false)

        activeConnection = conn
        rxBuffer.removeAll(keepingCapacity: true)
        lastPingUptimeNs = 0
        lastReceivedUptimeNs = DispatchTime.now().uptimeNanoseconds

        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self, self.activeConnection === conn else { return }
            switch state {
            case .ready:
                self.lastReceivedUptimeNs = DispatchTime.now().uptimeNanoseconds
                self.lastPingUptimeNs = 0
                DispatchQueue.main.async {
                    self.isConnected = true
                    self.rttMs = -1
                }
                self.startHeartbeatTimer(for: conn)
                self.receiveNext(on: conn)
            case .waiting, .failed, .cancelled:
                self.detachClient(expected: conn, notify: true)
            default:
                break
            }
        }

        conn.start(queue: queue)
    }

    private func receiveNext(on conn: NWConnection) {
        guard activeConnection === conn else { return }

        conn.receive(minimumIncompleteLength: 1, maximumLength: 512) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            guard self.activeConnection === conn else { return }

            if let data = data, !data.isEmpty {
                self.handleIncoming(data, on: conn)
            }

            if isComplete || error != nil {
                self.detachClient(expected: conn, notify: true)
                return
            }

            // Guarantee receive loop continues on every valid non-error, non-complete branch
            if self.activeConnection === conn {
                self.receiveNext(on: conn)
            }
        }
    }

    private func handleIncoming(_ data: Data, on conn: NWConnection) {
        rxBuffer.append(contentsOf: data)
        if rxBuffer.count > 1024 {
            rxBuffer.removeAll(keepingCapacity: true)
            return
        }

        var offset = 0
        while rxBuffer.count - offset >= ProtocolPacket.frameSize {
            if rxBuffer[offset] != ProtocolPacket.magicByte {
                offset += 1
                continue
            }

            // Refresh dead-link watchdog timestamp on EVERY valid 8-byte frame
            let now = DispatchTime.now().uptimeNanoseconds
            lastReceivedUptimeNs = now

            let flags = rxBuffer[offset + 3]
            if (flags & ProtocolPacket.flagHeartbeatPing) != 0 {
                if (flags & ProtocolPacket.flagHeartbeatPong) != 0 {
                    if lastPingUptimeNs > 0 {
                        let ms = Int((now - lastPingUptimeNs) / 1_000_000)
                        lastPingUptimeNs = 0
                        if ms >= 0 && ms < 5000 {
                            DispatchQueue.main.async {
                                self.rttMs = ms
                            }
                        }
                    }
                } else {
                    // Windows host initiated PING -> reply with strictly aligned 8-byte PONG (flags | 0x04)
                    let pongFlags = flags | ProtocolPacket.flagHeartbeatPong
                    let pong = ProtocolPacket.encode(
                        keyMask: lastKeyMask,
                        retriggerMask: 0,
                        flags: pongFlags,
                        deltaX: 0.0
                    )
                    sendPacket(pong, on: conn)
                }
            }

            offset += ProtocolPacket.frameSize
        }

        if offset > 0 {
            if offset >= rxBuffer.count {
                rxBuffer.removeAll(keepingCapacity: true)
            } else {
                rxBuffer.removeFirst(offset)
            }
        }
    }

    private func sendPacket(_ data: Data, on conn: NWConnection) {
        guard activeConnection === conn else { return }
        conn.send(content: data, completion: .contentProcessed { [weak self] error in
            guard let self = self, error != nil else { return }
            self.queue.async {
                self.detachClient(expected: conn, notify: true)
            }
        })
    }

    private func startHeartbeatTimer(for conn: NWConnection) {
        heartbeatTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(
            deadline: .now() + .seconds(Self.heartbeatIntervalSec),
            repeating: .seconds(Self.heartbeatIntervalSec)
        )
        timer.setEventHandler { [weak self] in
            guard let self = self, self.activeConnection === conn else { return }

            let now = DispatchTime.now().uptimeNanoseconds
            if self.lastReceivedUptimeNs > 0 && now >= self.lastReceivedUptimeNs {
                let silentNs = now - self.lastReceivedUptimeNs
                if silentNs >= Self.watchdogTimeoutNs {
                    // Host stopped responding over USB/Wi-Fi (half-open socket) -> detach cleanly
                    self.detachClient(expected: conn, notify: true)
                    return
                }
            }

            self.lastPingUptimeNs = now
            let flags = ProtocolPacket.flagHeartbeatPing |
                (self.lastSliderActive ? ProtocolPacket.flagSliderActive : 0)
            let ping = ProtocolPacket.encode(
                keyMask: self.lastKeyMask,
                retriggerMask: 0,
                flags: flags,
                deltaX: 0.0
            )
            self.sendPacket(ping, on: conn)
        }
        timer.resume()
        heartbeatTimer = timer
    }

    private func detachClient(expected: NWConnection?, notify: Bool) {
        if let expected = expected, activeConnection !== expected {
            return
        }

        heartbeatTimer?.cancel()
        heartbeatTimer = nil
        lastPingUptimeNs = 0
        lastReceivedUptimeNs = 0
        rxBuffer.removeAll(keepingCapacity: true)

        if let old = activeConnection {
            activeConnection = nil
            old.stateUpdateHandler = nil
            old.cancel()
        }

        if notify && activeConnection == nil {
            DispatchQueue.main.async {
                self.isConnected = false
                self.rttMs = -1
            }
        }
    }

    private func stopOnQueue() {
        detachClient(expected: nil, notify: false)
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        DispatchQueue.main.async {
            self.isListening = false
            self.isConnected = false
            self.rttMs = -1
        }
    }

    private static func queryLocalIPv4Addresses() -> [String] {
        var result: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING)
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback, let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(
                    addr,
                    socklen_t(addr.pointee.sa_len),
                    &hostBuffer,
                    socklen_t(hostBuffer.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                ) == 0 {
                    let ip = String(cString: hostBuffer)
                    if !ip.hasPrefix("169.254.") && !result.contains(ip) {
                        result.append(ip)
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return result
    }
}
