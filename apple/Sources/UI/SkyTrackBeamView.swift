import SwiftUI
import UIKit

/// Weak proxy to prevent CADisplayLink retain cycles.
private final class DisplayLinkProxy {
    weak var target: SkyTrackBeamCanvasView?
    init(target: SkyTrackBeamCanvasView) {
        self.target = target
    }
    @objc func tick() {
        target?.handleDisplayLinkTick()
    }
}

/// High-refresh-rate (60/120Hz ProMotion) CoreGraphics Sky Track beam & touch indicator renderer.
/// - Driven exclusively by `CADisplayLink`, auto-pausing to 0% idle overhead when no touches/trails remain.
/// - Renders each finger's 1D horizontal beam as unified continuous monotonic ribbon polygons with
///   smooth multi-stop gradients (zero `.round` cap overlap -> zero bead/dot artifacts).
/// - Completely decoupled from SwiftUI body diffing and custom background wallpaper layers.
final class SkyTrackBeamCanvasView: UIView {
    weak var engine: TouchEngine? {
        didSet {
            if oldValue !== engine {
                oldValue?.onSkyVisualsMutated = nil
                engine?.onSkyVisualsMutated = { [weak self] in
                    self?.wakeAndRedraw()
                }
            }
        }
    }

    var trackOriginX: CGFloat = 0
    var isDarkMode: Bool = true
    var isSliderActiveVisual: Bool = false

    private var displayLink: CADisplayLink?
    private let edgePadding: CGFloat = 14.0
    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        registerAppearanceObserver()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func registerAppearanceObserver() {
        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: SkyTrackBeamCanvasView, _) in
                self.handleAppearanceTraitChanged()
            }
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if #unavailable(iOS 17.0),
           traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            handleAppearanceTraitChanged()
        }
    }

    private func handleAppearanceTraitChanged() {
        let nextDark = (traitCollection.userInterfaceStyle == .dark)
        guard nextDark != isDarkMode else { return }
        isDarkMode = nextDark

        // Subtle 0.2s fade on underlying Sky Track ruler/canvas only
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.20
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(fade, forKey: "themeAppearanceFade")

        setNeedsDisplay()
    }

    deinit {
        stopDisplayLink()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            isDarkMode = (traitCollection.userInterfaceStyle == .dark)
            ensureDisplayLink()
            wakeAndRedraw()
        } else {
            stopDisplayLink()
        }
    }

    func wakeAndRedraw() {
        ensureDisplayLink()
        if let eng = engine, eng.hasActiveSkyAnimations {
            displayLink?.isPaused = false
        }
        setNeedsDisplay()
    }

    private func ensureDisplayLink() {
        guard displayLink == nil, window != nil else { return }
        let proxy = DisplayLinkProxy(target: self)
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.isPaused = !(engine?.hasActiveSkyAnimations ?? false)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    func handleDisplayLinkTick() {
        guard let engine = engine else {
            displayLink?.isPaused = true
            return
        }
        let now = CACurrentMediaTime()
        engine.pruneExpiredSkyVisuals(now: now)
        setNeedsDisplay()

        if !engine.hasActiveSkyAnimations {
            displayLink?.isPaused = true
        }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 2, bounds.height > 2 else { return }
        ctx.clear(rect)

        let width = bounds.width
        let height = bounds.height
        let midY = height * 0.5
        let minX = min(edgePadding, width * 0.5)
        let maxX = max(minX, width - edgePadding)

        // Theme-adaptive colors
        let cyanRGB: (CGFloat, CGFloat, CGFloat) = isDarkMode ? (0.0, 0.94, 1.0) : (0.0, 0.48, 0.55)
        let outerRGB: (CGFloat, CGFloat, CGFloat) = isDarkMode ? (0.0, 0.94, 1.0) : (0.0, 0.47, 0.59)
        let midGlowRGB: (CGFloat, CGFloat, CGFloat) = isDarkMode ? (0.30, 0.97, 1.0) : (0.0, 0.72, 0.86)
        let coreRGB: (CGFloat, CGFloat, CGFloat) = isDarkMode ? (0.90, 0.995, 1.0) : (0.35, 0.94, 1.0)

        // 1. Ruler ticks & center horizontal rail
        drawTrackRuler(ctx: ctx, width: width, height: height, minX: minX, maxX: maxX, midY: midY, cyanRGB: cyanRGB)

        guard let engine = engine else { return }
        let now = CACurrentMediaTime()
        let trailLife = TouchEngine.trailLifetime
        let fadeLife = TouchEngine.indicatorFadeLifetime

        ctx.saveGState()
        if isDarkMode {
            ctx.setBlendMode(.plusLighter)
        } else {
            ctx.setBlendMode(.normal)
        }

        // 2. Per-finger independent zero-seam 1D glowing horizontal beams locked to midY
        for (_, rawPoints) in engine.sliderTrails {
            guard rawPoints.count >= 2 else { continue }
            drawFingerSeamlessBeam(
                ctx: ctx,
                rawPoints: rawPoints,
                now: now,
                trailLife: trailLife,
                minX: minX,
                maxX: maxX,
                midY: midY,
                outerRGB: outerRGB,
                midGlowRGB: midGlowRGB,
                coreRGB: coreRGB
            )
        }

        // 3. Fast shrink-fade indicators on finger lift (100ms: scale 1.0 -> 0.3, alpha 1.0 -> 0.0)
        for fading in engine.fadingIndicators {
            let age = now - fading.liftTimestamp
            if age < 0 || age > fadeLife { continue }
            let progress = CGFloat(max(0.0, min(1.0, 1.0 - age / fadeLife)))
            let vx = min(max(fading.x - trackOriginX, minX), maxX)
            drawTouchIndicator(
                ctx: ctx,
                x: vx,
                midY: midY,
                trackHeight: height,
                scale: 0.30 + 0.70 * progress,
                alpha: progress * progress,
                outerRGB: outerRGB,
                coreRGB: coreRGB
            )
        }

        // 4. Active touch indicators (strictly driven by active sliderLastX, never trail.last)
        for (_, rawX) in engine.sliderLastX {
            let vx = min(max(rawX - trackOriginX, minX), maxX)
            drawTouchIndicator(
                ctx: ctx,
                x: vx,
                midY: midY,
                trackHeight: height,
                scale: 1.0,
                alpha: 1.0,
                outerRGB: outerRGB,
                coreRGB: coreRGB
            )
        }

        ctx.restoreGState()
    }

    private func drawTrackRuler(
        ctx: CGContext,
        width: CGFloat,
        height: CGFloat,
        minX: CGFloat,
        maxX: CGFloat,
        midY: CGFloat,
        cyanRGB: (CGFloat, CGFloat, CGFloat)
    ) {
        let ticks = 24
        let step = width / CGFloat(ticks)
        let tickBase: CGFloat = isDarkMode ? 1.0 : 0.0
        let majorAlpha: CGFloat = isDarkMode ? 0.34 : 0.34
        let minorAlpha: CGFloat = isDarkMode ? 0.18 : 0.22

        for i in 1..<ticks {
            let x = CGFloat(i) * step
            let major = (i % 4 == 0)
            let len: CGFloat = major ? 14 : 7
            let alpha: CGFloat = major ? majorAlpha : minorAlpha
            ctx.setStrokeColor(red: tickBase, green: tickBase, blue: tickBase, alpha: alpha)
            ctx.setLineWidth(major ? 1.6 : 1.1)
            ctx.move(to: CGPoint(x: x, y: 4))
            ctx.addLine(to: CGPoint(x: x, y: 4 + len))
            ctx.move(to: CGPoint(x: x, y: height - 4))
            ctx.addLine(to: CGPoint(x: x, y: height - 4 - len))
            ctx.strokePath()
        }

        // Horizontal center rail line (midY) — high contrast in both Light & Dark modes
        let railAlpha: CGFloat = isDarkMode
            ? (isSliderActiveVisual ? 0.45 : 0.26)
            : (isSliderActiveVisual ? 0.54 : 0.34)
        ctx.setStrokeColor(red: cyanRGB.0, green: cyanRGB.1, blue: cyanRGB.2, alpha: railAlpha)
        ctx.setLineWidth(1.5)
        ctx.move(to: CGPoint(x: minX, y: midY))
        ctx.addLine(to: CGPoint(x: maxX, y: midY))
        ctx.strokePath()

        // Prominent vertical center reference tick
        let centerAlpha: CGFloat = isDarkMode ? 0.48 : 0.50
        ctx.setStrokeColor(red: cyanRGB.0, green: cyanRGB.1, blue: cyanRGB.2, alpha: centerAlpha)
        ctx.setLineWidth(1.8)
        let centerPad = max(8.0, height * 0.14)
        ctx.move(to: CGPoint(x: width * 0.5, y: centerPad))
        ctx.addLine(to: CGPoint(x: width * 0.5, y: height - centerPad))
        ctx.strokePath()
    }

    private struct ClampedSample {
        let x: CGFloat
        let life: CGFloat // 0.0 (expired tail) ... 1.0 (fresh head)
    }

    private func drawFingerSeamlessBeam(
        ctx: CGContext,
        rawPoints: [SliderTrailPoint],
        now: CFTimeInterval,
        trailLife: CFTimeInterval,
        minX: CGFloat,
        maxX: CGFloat,
        midY: CGFloat,
        outerRGB: (CGFloat, CGFloat, CGFloat),
        midGlowRGB: (CGFloat, CGFloat, CGFloat),
        coreRGB: (CGFloat, CGFloat, CGFloat)
    ) {
        // Clamp X, compute real-time life, and skip stationary sub-pixel jitter
        var samples: [ClampedSample] = []
        samples.reserveCapacity(rawPoints.count)

        for pt in rawPoints {
            let age = now - pt.timestamp
            if age < 0 || age > trailLife { continue }
            let life = CGFloat(max(0.0, min(1.0, 1.0 - age / trailLife)))
            let cx = min(max(pt.x - trackOriginX, minX), maxX)

            if let prev = samples.last, abs(cx - prev.x) < 0.5 {
                // Keep fresher timestamp at stationary position without creating zero-length bead
                samples[samples.count - 1] = ClampedSample(x: cx, life: life)
            } else {
                samples.append(ClampedSample(x: cx, life: life))
            }
        }
        guard samples.count >= 2 else { return }

        // Split into monotonic X runs so each run renders as ONE unified continuous polygon + ONE smooth gradient
        var runs: [[ClampedSample]] = []
        var currentRun: [ClampedSample] = [samples[0]]
        var currentDir: CGFloat = 0

        for i in 1..<samples.count {
            let prev = samples[i - 1]
            let curr = samples[i]
            let dx = curr.x - prev.x
            if abs(dx) < 0.5 { continue }
            let dir: CGFloat = dx > 0 ? 1.0 : -1.0

            if currentDir == 0 {
                currentDir = dir
                currentRun.append(curr)
            } else if dir == currentDir {
                currentRun.append(curr)
            } else {
                if currentRun.count >= 2 {
                    runs.append(currentRun)
                }
                currentRun = [prev, curr]
                currentDir = dir
            }
        }
        if currentRun.count >= 2 {
            runs.append(currentRun)
        }

        // Render 3 seamless ribbon layers from outer soft halo -> mid glow -> bright inner core
        for run in runs {
            // Layer 1: Lush soft outer halo (18pt head -> 2pt tail)
            fillMonotonicRibbon(
                ctx: ctx,
                run: run,
                midY: midY,
                minHalfW: 1.0,
                maxHalfW: 9.0,
                rgb: outerRGB,
                maxAlpha: isDarkMode ? 0.36 : 0.30,
                alphaPower: 1.7
            )
            // Layer 2: Saturated mid glow (9pt head -> 1pt tail)
            fillMonotonicRibbon(
                ctx: ctx,
                run: run,
                midY: midY,
                minHalfW: 0.5,
                maxHalfW: 4.5,
                rgb: midGlowRGB,
                maxAlpha: isDarkMode ? 0.52 : 0.50,
                alphaPower: 1.5
            )
            // Layer 3: Crisp luminous inner core (4.2pt head -> 0.5pt tail)
            fillMonotonicRibbon(
                ctx: ctx,
                run: run,
                midY: midY,
                minHalfW: 0.25,
                maxHalfW: 2.1,
                rgb: coreRGB,
                maxAlpha: isDarkMode ? 0.96 : 0.92,
                alphaPower: 1.35
            )
        }
    }

    /// Fills a single monotonic run as ONE unified tapered polygon with a rounded leading tip
    /// and a single smooth multi-stop horizontal CGGradient — zero overlaps, zero beads.
    private func fillMonotonicRibbon(
        ctx: CGContext,
        run: [ClampedSample],
        midY: CGFloat,
        minHalfW: CGFloat,
        maxHalfW: CGFloat,
        rgb: (CGFloat, CGFloat, CGFloat),
        maxAlpha: CGFloat,
        alphaPower: CGFloat
    ) {
        guard let first = run.first, let last = run.last else { return }
        let span = last.x - first.x
        guard abs(span) >= 0.5 else { return }
        let dir: CGFloat = span > 0 ? 1.0 : -1.0

        func halfWidth(for life: CGFloat) -> CGFloat {
            minHalfW + (maxHalfW - minHalfW) * life
        }

        let headR = halfWidth(for: last.life)
        let tailX = first.x
        let tipX = last.x + dir * headR
        let totalLen = abs(tipX - tailX)
        guard totalLen >= 0.5 else { return }

        // Build ONE continuous closed polygon path: top contour -> semicircular head cap -> bottom contour
        let path = CGMutablePath()
        path.move(to: CGPoint(x: first.x, y: midY - halfWidth(for: first.life)))
        for i in 1..<run.count {
            let s = run[i]
            path.addLine(to: CGPoint(x: s.x, y: midY - halfWidth(for: s.life)))
        }

        // Smooth semicircular leading cap at the head tip only (never between interior samples!)
        let arcSteps = 8
        for step in 1...arcSteps {
            let t = CGFloat(step) / CGFloat(arcSteps)
            let theta = -CGFloat.pi * 0.5 + t * CGFloat.pi
            let px = last.x + dir * headR * cos(theta)
            let py = midY + headR * sin(theta)
            path.addLine(to: CGPoint(x: px, y: py))
        }

        for i in stride(from: run.count - 1, through: 0, by: -1) {
            let s = run[i]
            path.addLine(to: CGPoint(x: s.x, y: midY + halfWidth(for: s.life)))
        }
        path.closeSubpath()

        // Build smooth multi-stop gradient aligned to every sample along the run
        var cgColors: [CGColor] = []
        var locations: [CGFloat] = []
        cgColors.reserveCapacity(run.count + 1)
        locations.reserveCapacity(run.count + 1)

        var lastLoc: CGFloat = -1.0
        for s in run {
            let loc = min(1.0, max(0.0, abs(s.x - tailX) / totalLen))
            if loc <= lastLoc + 0.001 && !locations.isEmpty {
                continue
            }
            let a = maxAlpha * pow(s.life, alphaPower)
            cgColors.append(UIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: a).cgColor)
            locations.append(loc)
            lastLoc = loc
        }

        // Ensure head tip stop at 1.0
        let headAlpha = maxAlpha * pow(last.life, alphaPower)
        if lastLoc < 0.999 {
            cgColors.append(UIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: headAlpha).cgColor)
            locations.append(1.0)
        }
        guard cgColors.count >= 2,
              let gradient = CGGradient(colorsSpace: colorSpace, colors: cgColors as CFArray, locations: locations) else {
            return
        }

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: tailX, y: midY),
            end: CGPoint(x: tipX, y: midY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()
    }

    private func drawTouchIndicator(
        ctx: CGContext,
        x: CGFloat,
        midY: CGFloat,
        trackHeight: CGFloat,
        scale: CGFloat,
        alpha: CGFloat,
        outerRGB: (CGFloat, CGFloat, CGFloat),
        coreRGB: (CGFloat, CGFloat, CGFloat)
    ) {
        // 1. Short vertical light needle (~40% track height) fading smoothly at both ends
        let halfNeedle = max(14.0, trackHeight * 0.20) * scale
        let needleTop = CGPoint(x: x, y: midY - halfNeedle)
        let needleBottom = CGPoint(x: x, y: midY + halfNeedle)
        let needleW = max(1.0, 2.2 * scale)

        let needleColors: [CGColor] = [
            UIColor(red: outerRGB.0, green: outerRGB.1, blue: outerRGB.2, alpha: 0).cgColor,
            UIColor(red: outerRGB.0, green: outerRGB.1, blue: outerRGB.2, alpha: 0.90 * alpha).cgColor,
            UIColor(red: coreRGB.0, green: coreRGB.1, blue: coreRGB.2, alpha: 0.96 * alpha).cgColor,
            UIColor(red: outerRGB.0, green: outerRGB.1, blue: outerRGB.2, alpha: 0.90 * alpha).cgColor,
            UIColor(red: outerRGB.0, green: outerRGB.1, blue: outerRGB.2, alpha: 0).cgColor
        ]
        let needleLocs: [CGFloat] = [0.0, 0.25, 0.50, 0.75, 1.0]
        if let needleGrad = CGGradient(colorsSpace: colorSpace, colors: needleColors as CFArray, locations: needleLocs) {
            ctx.saveGState()
            let needleRect = CGRect(x: x - needleW * 0.5, y: needleTop.y, width: needleW, height: halfNeedle * 2.0)
            let needlePath = UIBezierPath(roundedRect: needleRect, cornerRadius: needleW * 0.5).cgPath
            ctx.addPath(needlePath)
            ctx.clip()
            ctx.drawLinearGradient(needleGrad, start: needleTop, end: needleBottom, options: [])
            ctx.restoreGState()
        }

        // 2. Soft radial ambient halo
        let haloR = max(2.0, 34.0 * scale)
        let haloColors: [CGColor] = [
            UIColor(red: outerRGB.0, green: outerRGB.1, blue: outerRGB.2, alpha: (isDarkMode ? 0.62 : 0.42) * alpha).cgColor,
            UIColor(red: outerRGB.0, green: outerRGB.1, blue: outerRGB.2, alpha: (isDarkMode ? 0.18 : 0.12) * alpha).cgColor,
            UIColor(red: outerRGB.0, green: outerRGB.1, blue: outerRGB.2, alpha: 0).cgColor
        ]
        let haloLocs: [CGFloat] = [0.0, 0.45, 1.0]
        if let haloGrad = CGGradient(colorsSpace: colorSpace, colors: haloColors as CFArray, locations: haloLocs) {
            let center = CGPoint(x: x, y: midY)
            ctx.drawRadialGradient(
                haloGrad,
                startCenter: center,
                startRadius: 1.0 * scale,
                endCenter: center,
                endRadius: haloR,
                options: []
            )
        }

        // 3. Outer glowing ring
        let outerR = 16.5 * scale
        ctx.setStrokeColor(red: outerRGB.0, green: outerRGB.1, blue: outerRGB.2, alpha: 0.92 * alpha)
        ctx.setLineWidth(2.0 * scale)
        ctx.strokeEllipse(in: CGRect(x: x - outerR, y: midY - outerR, width: outerR * 2, height: outerR * 2))

        // 4. Inner bright ring
        let innerR = 10.2 * scale
        ctx.setStrokeColor(red: coreRGB.0, green: coreRGB.1, blue: coreRGB.2, alpha: 0.95 * alpha)
        ctx.setLineWidth(1.6 * scale)
        ctx.strokeEllipse(in: CGRect(x: x - innerR, y: midY - innerR, width: innerR * 2, height: innerR * 2))

        // 5. Luminous center core dot
        let dotR = 4.6 * scale
        ctx.setFillColor(red: coreRGB.0, green: coreRGB.1, blue: coreRGB.2, alpha: alpha)
        ctx.fillEllipse(in: CGRect(x: x - dotR, y: midY - dotR, width: dotR * 2, height: dotR * 2))
    }
}

struct SkyTrackBeamOverlay: UIViewRepresentable {
    let engine: TouchEngine
    let trackOriginX: CGFloat
    let isActive: Bool

    func makeUIView(context: Context) -> SkyTrackBeamCanvasView {
        let view = SkyTrackBeamCanvasView()
        view.engine = engine
        view.trackOriginX = trackOriginX
        view.isDarkMode = (view.traitCollection.userInterfaceStyle == .dark)
        view.isSliderActiveVisual = isActive
        return view
    }

    func updateUIView(_ uiView: SkyTrackBeamCanvasView, context: Context) {
        uiView.engine = engine
        let resolvedDark = (uiView.traitCollection.userInterfaceStyle == .dark)
        let needsRedraw = uiView.trackOriginX != trackOriginX
            || uiView.isDarkMode != resolvedDark
            || uiView.isSliderActiveVisual != isActive
        uiView.trackOriginX = trackOriginX
        uiView.isDarkMode = resolvedDark
        uiView.isSliderActiveVisual = isActive
        if needsRedraw {
            uiView.setNeedsDisplay()
        }
    }
}
