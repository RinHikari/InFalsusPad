import SwiftUI
import UIKit

enum TouchRole {
    case slider
    case key
}

struct SliderTrailPoint {
    let x: CGFloat
    let timestamp: CFTimeInterval
}

struct FadingSliderIndicator {
    let x: CGFloat
    let liftTimestamp: CFTimeInterval
}

/// Core multi-touch state machine driven directly by UIKit `touchesBegan/Moved/Ended/Cancelled`.
/// Uses `ObjectIdentifier(touch)` for permanent ownership locking without SwiftUI gesture latency.
/// Both Sky Track (`CADisplayLink`) and 6K Ground Keys (`CALayer` with `CATransaction.setDisableActions(true)`)
/// are driven via direct callbacks so high-frequency arcade touches NEVER trigger SwiftUI body re-evaluation.
final class TouchEngine: ObservableObject {
    static let trailLifetime: CFTimeInterval = 0.22 // 220ms smooth horizontal beam decay
    static let indicatorFadeLifetime: CFTimeInterval = 0.10 // 100ms crisp lift shrink-fade
    private static let maxTrailPointsPerFinger: Int = 56

    let server: PadTcpServer
    let haptics: PadHaptics

    @Published var settings: PadSettings
    @Published private(set) var isSliderActive: Bool = false

    // Direct zero-overhead state read by SkyTrackBeamCanvasView & GroundKeysCanvasView
    // (NOT @Published -> zero SwiftUI view diffing during 120Hz sliding or rapid 6K tapping!)
    private(set) var trackPressed: [Bool] = Array(repeating: false, count: 6)
    private(set) var trackFingerCounts: [Int] = Array(repeating: 0, count: 6)
    private(set) var retriggerFlashTimestamps: [CFTimeInterval] = Array(repeating: 0, count: 6)
    private(set) var sliderLastX: [ObjectIdentifier: CGFloat] = [:]
    private(set) var sliderTrails: [ObjectIdentifier: [SliderTrailPoint]] = [:]
    private(set) var fadingIndicators: [FadingSliderIndicator] = []

    /// Invoked immediately on Sky Track touch mutations to wake CADisplayLink.
    var onSkyVisualsMutated: (() -> Void)?

    /// Invoked immediately on 6K key state mutations for 0ms CALayer highlight updates.
    var onKeysVisualsMutated: (() -> Void)?

    var canvasSize: CGSize = .zero
    var topBarHeight: CGFloat = 0

    private var pointerRoles: [ObjectIdentifier: TouchRole] = [:]
    private var keyFingerTrack: [ObjectIdentifier: Int] = [:]
    private var trackPointers: [Set<ObjectIdentifier>] = Array(repeating: Set<ObjectIdentifier>(), count: 6)

    private var escPressed: Bool = false
    private var rPressed: Bool = false
    private var escPulseWorkItem: DispatchWorkItem?
    private var rPulseWorkItem: DispatchWorkItem?

    init(server: PadTcpServer, haptics: PadHaptics, settings: PadSettings) {
        self.server = server
        self.haptics = haptics
        self.settings = settings
    }

    var hasActiveSkyAnimations: Bool {
        !sliderLastX.isEmpty || !sliderTrails.isEmpty || !fadingIndicators.isEmpty
    }

    var playableRect: CGRect {
        let dz = CGFloat(settings.edgeDeadzonePt)
        let left = dz
        // Keep clear breathing room below top status bar capsule so deadzone dashed line never crosses it
        let top = topBarHeight + max(8.0, dz * 0.35)
        let width = max(60, canvasSize.width - dz * 2.0)
        let height = max(60, canvasSize.height - top - dz * 0.5)
        return CGRect(x: left, y: top, width: width, height: height)
    }

    var splitY: CGFloat {
        let rect = playableRect
        return rect.minY + rect.height * CGFloat(settings.skyRatio)
    }

    var skyTrackRect: CGRect {
        let rect = playableRect
        return CGRect(
            x: rect.minX,
            y: rect.minY,
            width: rect.width,
            height: max(24, splitY - rect.minY - 5.0)
        )
    }

    func keyRect(at index: Int) -> CGRect {
        let rect = playableRect
        let gap = CGFloat(settings.keyGapPt)
        let top = splitY + 5.0
        let height = max(24, rect.maxY - top)
        let totalGaps = gap * 5.0
        let keyWidth = max(12, (rect.width - totalGaps) / 6.0)
        let x = rect.minX + CGFloat(index) * (keyWidth + gap)
        return CGRect(x: x, y: top, width: keyWidth, height: height)
    }

    func updateLayout(size: CGSize, topBarHeight: CGFloat) {
        self.canvasSize = size
        self.topBarHeight = topBarHeight
    }

    func updateSettings(_ next: PadSettings) {
        var clean = next
        clean.sanitize()
        settings = clean
        clean.save()
        onKeysVisualsMutated?()
        onSkyVisualsMutated?()
    }

    private func hitTestKeyIndex(x: CGFloat) -> Int {
        let rect = playableRect
        guard x >= rect.minX && x <= rect.maxX else { return -1 }
        let relX = x - rect.minX
        let idx = Int(floor(relX / (rect.width / 6.0)))
        return min(max(idx, 0), 5)
    }

    private func computeKeyMask() -> UInt8 {
        var mask: UInt8 = 0
        for i in 0..<6 {
            if !trackPointers[i].isEmpty {
                mask |= UInt8(1 << i)
            }
        }
        if escPressed { mask |= UInt8(1 << 6) }
        if rPressed { mask |= UInt8(1 << 7) }
        return mask
    }

    func setFunctionKey(esc: Bool? = nil, r: Bool? = nil) {
        var changed = false
        var pressedDown = false
        if let esc = esc, esc != escPressed {
            escPressed = esc
            changed = true
            if esc { pressedDown = true }
        }
        if let r = r, r != rPressed {
            rPressed = r
            changed = true
            if r { pressedDown = true }
        }
        if changed {
            server.sendStateFrame(
                keyMask: computeKeyMask(),
                retriggerMask: 0,
                sliderActive: !sliderLastX.isEmpty,
                deltaX: 0
            )
            if pressedDown && settings.hapticEnabled {
                haptics.triggerKey(strength: 1)
            }
        }
    }

    /// Sends a clean non-blocking 70ms press-and-release pulse for `ESC` or `R`
    /// so tapping native SwiftUI buttons never gets stuck in a pressed protocol state.
    func pulseFunctionKey(esc: Bool = false, r: Bool = false) {
        if esc {
            escPulseWorkItem?.cancel()
            setFunctionKey(esc: true)
            let work = DispatchWorkItem { [weak self] in
                self?.escPulseWorkItem = nil
                self?.setFunctionKey(esc: false)
            }
            escPulseWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.07, execute: work)
        }
        if r {
            rPulseWorkItem?.cancel()
            setFunctionKey(r: true)
            let work = DispatchWorkItem { [weak self] in
                self?.rPulseWorkItem = nil
                self?.setFunctionKey(r: false)
            }
            rPulseWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.07, execute: work)
        }
    }

    func handleTouchBegan(id: ObjectIdentifier, point: CGPoint) {
        guard canvasSize.width > 0 && canvasSize.height > 0 else { return }
        let rect = playableRect
        guard rect.contains(point) else { return }

        if point.y < splitY {
            pointerRoles[id] = .slider
            sliderLastX[id] = point.x

            // Dispatch 8-byte TCP frame FIRST before updating visual state
            server.sendStateFrame(
                keyMask: computeKeyMask(),
                retriggerMask: 0,
                sliderActive: true,
                deltaX: 0
            )

            appendTrail(id: id, x: point.x)
            syncSliderActiveFlag()
            onSkyVisualsMutated?()
        } else {
            let trackIdx = hitTestKeyIndex(x: point.x)
            guard trackIdx >= 0 else { return }

            pointerRoles[id] = .key
            keyFingerTrack[id] = trackIdx

            var retriggerMask: UInt8 = 0
            if !trackPointers[trackIdx].isEmpty {
                retriggerMask |= UInt8(1 << trackIdx)
                retriggerFlashTimestamps[trackIdx] = CACurrentMediaTime()
            }
            trackPointers[trackIdx].insert(id)

            // 1. Send 8-byte TCP frame FIRST (zero latency)
            server.sendStateFrame(
                keyMask: computeKeyMask(),
                retriggerMask: retriggerMask,
                sliderActive: !sliderLastX.isEmpty,
                deltaX: 0
            )
            // 2. Update 6K CALayer visuals instantaneously (0ms, no SwiftUI re-layout)
            syncTrackVisuals()
            if settings.hapticEnabled {
                haptics.triggerKey(strength: settings.hapticStrength)
            }
        }
    }

    func handleTouchMoved(id: ObjectIdentifier, point: CGPoint) {
        guard let role = pointerRoles[id] else { return }

        if role == .slider {
            // Unclamped boundary overflow tracking: continues reporting deltaX even outside track bounds
            guard let prevX = sliderLastX[id] else { return }
            let dx = point.x - prevX
            sliderLastX[id] = point.x

            let width = playableRect.width > 1 ? playableRect.width : canvasSize.width
            let normalizedDelta = Float((dx / width) * 1000.0)
            if normalizedDelta != 0 {
                server.sendStateFrame(
                    keyMask: computeKeyMask(),
                    retriggerMask: 0,
                    sliderActive: true,
                    deltaX: normalizedDelta
                )
            }

            appendTrail(id: id, x: point.x)
            onSkyVisualsMutated?()
            return
        }

        // KEY finger slide-across-keys
        guard settings.slideAcrossKeys, let oldTrack = keyFingerTrack[id] else { return }
        let newTrack = hitTestKeyIndex(x: point.x)
        guard newTrack != oldTrack else { return }

        trackPointers[oldTrack].remove(id)
        var retriggerMask: UInt8 = 0
        if newTrack >= 0 {
            if !trackPointers[newTrack].isEmpty {
                retriggerMask |= UInt8(1 << newTrack)
                retriggerFlashTimestamps[newTrack] = CACurrentMediaTime()
            }
            trackPointers[newTrack].insert(id)
            keyFingerTrack[id] = newTrack
        } else {
            keyFingerTrack.removeValue(forKey: id)
        }

        server.sendStateFrame(
            keyMask: computeKeyMask(),
            retriggerMask: retriggerMask,
            sliderActive: !sliderLastX.isEmpty,
            deltaX: 0
        )
        syncTrackVisuals()
        if newTrack >= 0 && settings.hapticEnabled {
            haptics.triggerKey(strength: settings.hapticStrength)
        }
    }

    func handleTouchEndedOrCancelled(id: ObjectIdentifier) {
        guard let role = pointerRoles.removeValue(forKey: id) else { return }

        if role == .slider {
            // Immediately detach active touch and transfer to independent 100ms shrink-fade list
            let lastX = sliderLastX.removeValue(forKey: id)
            server.sendStateFrame(
                keyMask: computeKeyMask(),
                retriggerMask: 0,
                sliderActive: !sliderLastX.isEmpty,
                deltaX: 0
            )

            if let x = lastX {
                fadingIndicators.append(FadingSliderIndicator(x: x, liftTimestamp: CACurrentMediaTime()))
            }
            syncSliderActiveFlag()
            onSkyVisualsMutated?()
            return
        }

        if let trackIdx = keyFingerTrack.removeValue(forKey: id), (0..<6).contains(trackIdx) {
            trackPointers[trackIdx].remove(id)
        }

        server.sendStateFrame(
            keyMask: computeKeyMask(),
            retriggerMask: 0,
            sliderActive: !sliderLastX.isEmpty,
            deltaX: 0
        )
        syncTrackVisuals()
    }

    func clearAllTouches() {
        escPulseWorkItem?.cancel()
        escPulseWorkItem = nil
        rPulseWorkItem?.cancel()
        rPulseWorkItem = nil

        pointerRoles.removeAll()
        sliderLastX.removeAll()
        keyFingerTrack.removeAll()
        for i in 0..<6 {
            trackPointers[i].removeAll()
        }
        sliderTrails.removeAll()
        fadingIndicators.removeAll()
        escPressed = false
        rPressed = false

        server.sendStateFrame(
            keyMask: 0,
            retriggerMask: 0,
            sliderActive: false,
            deltaX: 0
        )
        syncTrackVisuals()
        syncSliderActiveFlag()
        onSkyVisualsMutated?()
    }

    /// Called on every CADisplayLink frame to prune expired trail samples & fading indicators.
    func pruneExpiredSkyVisuals(now: CFTimeInterval) {
        let trailCutoff = now - Self.trailLifetime
        for key in Array(sliderTrails.keys) {
            guard var pts = sliderTrails[key] else { continue }
            pts.removeAll { $0.timestamp < trailCutoff }
            if pts.isEmpty {
                sliderTrails.removeValue(forKey: key)
            } else {
                sliderTrails[key] = pts
            }
        }

        if !fadingIndicators.isEmpty {
            let indCutoff = now - Self.indicatorFadeLifetime
            fadingIndicators.removeAll { $0.liftTimestamp < indCutoff }
        }
    }

    private func syncSliderActiveFlag() {
        let active = !sliderLastX.isEmpty
        if isSliderActive != active {
            isSliderActive = active
        }
    }

    private func syncTrackVisuals() {
        for i in 0..<6 {
            let cnt = trackPointers[i].count
            trackFingerCounts[i] = cnt
            trackPressed[i] = cnt > 0
        }
        onKeysVisualsMutated?()
    }

    private func appendTrail(id: ObjectIdentifier, x: CGFloat) {
        let now = CACurrentMediaTime()
        let cutoff = now - Self.trailLifetime
        var pts = sliderTrails[id] ?? []
        pts.append(SliderTrailPoint(x: x, timestamp: now))
        while pts.count > Self.maxTrailPointsPerFinger || (pts.first.map { $0.timestamp < cutoff } ?? false) {
            pts.removeFirst()
        }
        sliderTrails[id] = pts
    }
}
