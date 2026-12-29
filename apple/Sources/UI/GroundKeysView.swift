import SwiftUI
import UIKit

/// Pure UIKit / CALayer 6K ground key renderer delivering true 0ms instantaneous press & release feedback:
/// - Wraps EVERY state & geometry mutation in `CATransaction.setDisableActions(true)` (zero implicit animations).
/// - Completely decoupled from SwiftUI layout & Liquid Glass view trees (zero lag/stickiness under rapid multi-finger play).
/// - Provides high-contrast lane separation in Light Mode, Dark Mode, and Custom Photo Wallpaper mode.
final class GroundKeysCanvasView: UIView {
    private static let trackLabels = ["L-SIDE", "K1", "K2", "K3", "K4", "R-SIDE"]

    private final class KeySlotLayers {
        let container = CALayer()
        let activeGradient = CAGradientLayer()
        let topBar = CALayer()
        let label = CATextLayer()
        let countLabel = CATextLayer()
    }

    weak var engine: TouchEngine? {
        didSet {
            if oldValue !== engine {
                oldValue?.onKeysVisualsMutated = nil
                engine?.onKeysVisualsMutated = { [weak self] in
                    self?.syncVisualStatesInstant()
                }
            }
        }
    }

    var isDarkMode: Bool = true
    var hasPhotoBackground: Bool = false

    private let slots: [KeySlotLayers] = (0..<6).map { _ in KeySlotLayers() }
    private var lastAppliedFrames: [CGRect] = Array(repeating: .zero, count: 6)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isOpaque = false
        setupLayers()
        registerAppearanceObserver()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func registerAppearanceObserver() {
        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: GroundKeysCanvasView, _) in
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

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            isDarkMode = (traitCollection.userInterfaceStyle == .dark)
            syncAllInstant()
        }
    }

    private func handleAppearanceTraitChanged() {
        let nextDark = (traitCollection.userInterfaceStyle == .dark)
        guard nextDark != isDarkMode else { return }
        isDarkMode = nextDark

        // Subtle 0.2s fade on underlying playfield canvas only (never touches upper Liquid Glass or 0ms key presses)
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.20
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(fade, forKey: "themeAppearanceFade")

        syncAllInstant()
    }

    private func setupLayers() {
        let scale = UIScreen.main.scale
        for i in 0..<6 {
            let slot = slots[i]

            slot.container.cornerRadius = 18
            slot.container.cornerCurve = .continuous
            slot.container.masksToBounds = false

            slot.activeGradient.cornerRadius = 18
            slot.activeGradient.cornerCurve = .continuous
            slot.activeGradient.startPoint = CGPoint(x: 0.5, y: 0.0)
            slot.activeGradient.endPoint = CGPoint(x: 0.5, y: 1.0)
            slot.activeGradient.opacity = 0
            slot.container.addSublayer(slot.activeGradient)

            slot.topBar.cornerCurve = .continuous
            slot.container.addSublayer(slot.topBar)

            slot.label.string = Self.trackLabels[i]
            slot.label.font = UIFont.systemFont(ofSize: 15, weight: .heavy)
            slot.label.fontSize = 15
            slot.label.alignmentMode = .center
            slot.label.contentsScale = scale
            slot.container.addSublayer(slot.label)

            slot.countLabel.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .bold)
            slot.countLabel.fontSize = 12
            slot.countLabel.alignmentMode = .center
            slot.countLabel.contentsScale = scale
            slot.countLabel.isHidden = true
            slot.container.addSublayer(slot.countLabel)

            layer.addSublayer(slot.container)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        syncAllInstant()
    }

    func syncAllInstant() {
        guard let engine = engine else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for i in 0..<6 {
            let rect = engine.keyRect(at: i)
            let slot = slots[i]
            if lastAppliedFrames[i] != rect {
                lastAppliedFrames[i] = rect
                slot.container.frame = rect
                slot.container.shadowPath = UIBezierPath(roundedRect: CGRect(origin: .zero, size: rect.size), cornerRadius: 18).cgPath
                slot.activeGradient.frame = CGRect(origin: .zero, size: rect.size)

                let labelY = max(24, rect.height - 34)
                slot.label.frame = CGRect(x: 4, y: labelY, width: max(8, rect.width - 8), height: 22)
                slot.countLabel.frame = CGRect(x: 4, y: 20, width: max(8, rect.width - 8), height: 18)
            }
            applySlotStyle(index: i, slot: slot, rect: rect, engine: engine)
        }

        CATransaction.commit()
    }

    func syncVisualStatesInstant() {
        guard let engine = engine else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for i in 0..<6 {
            let rect = engine.keyRect(at: i)
            let slot = slots[i]
            if lastAppliedFrames[i] != rect {
                lastAppliedFrames[i] = rect
                slot.container.frame = rect
                slot.container.shadowPath = UIBezierPath(roundedRect: CGRect(origin: .zero, size: rect.size), cornerRadius: 18).cgPath
                slot.activeGradient.frame = CGRect(origin: .zero, size: rect.size)
                let labelY = max(24, rect.height - 34)
                slot.label.frame = CGRect(x: 4, y: labelY, width: max(8, rect.width - 8), height: 22)
                slot.countLabel.frame = CGRect(x: 4, y: 20, width: max(8, rect.width - 8), height: 18)
            }
            applySlotStyle(index: i, slot: slot, rect: rect, engine: engine)
        }

        CATransaction.commit()
    }

    private func applySlotStyle(
        index: Int,
        slot: KeySlotLayers,
        rect: CGRect,
        engine: TouchEngine
    ) {
        let isOuter = (index == 0 || index == 5)
        let active = engine.trackPressed[index]
        let fingerCount = engine.trackFingerCounts[index]

        // High-contrast semantic lane accents (deep saturated in Light Mode, neon in Dark Mode)
        let accent: UIColor
        if isDarkMode {
            accent = isOuter
                ? UIColor(red: 1.0, green: 0.165, blue: 0.52, alpha: 1.0)
                : UIColor(red: 0.0, green: 0.94, blue: 1.0, alpha: 1.0)
        } else {
            accent = isOuter
                ? UIColor(red: 0.78, green: 0.09, blue: 0.37, alpha: 1.0)
                : UIColor(red: 0.0, green: 0.48, blue: 0.56, alpha: 1.0)
        }

        // Card surface + crisp 1pt idle outline + soft subtle shadow (clear 8pt lane separation in Light Mode!)
        if isDarkMode {
            slot.container.backgroundColor = hasPhotoBackground
                ? UIColor(red: 0.06, green: 0.08, blue: 0.14, alpha: 0.36).cgColor
                : UIColor(red: 0.09, green: 0.12, blue: 0.19, alpha: 0.80).cgColor
            slot.container.borderColor = active
                ? accent.cgColor
                : UIColor(white: 1.0, alpha: hasPhotoBackground ? 0.26 : 0.20).cgColor
            slot.container.shadowOpacity = 0
        } else {
            slot.container.backgroundColor = hasPhotoBackground
                ? UIColor(white: 1.0, alpha: 0.38).cgColor
                : UIColor(white: 1.0, alpha: 0.84).cgColor
            slot.container.borderColor = active
                ? accent.cgColor
                : UIColor(white: 0.0, alpha: hasPhotoBackground ? 0.20 : 0.14).cgColor
            slot.container.shadowColor = UIColor.black.cgColor
            slot.container.shadowOpacity = hasPhotoBackground ? 0.05 : 0.08
            slot.container.shadowRadius = 6
            slot.container.shadowOffset = CGSize(width: 0, height: 2)
        }
        slot.container.borderWidth = active ? 2.2 : 1.0

        // Instantaneous full-key highlight fill (0ms toggle)
        slot.activeGradient.colors = [
            accent.withAlphaComponent(isDarkMode ? 0.54 : 0.34).cgColor,
            accent.withAlphaComponent(isDarkMode ? 0.18 : 0.12).cgColor
        ]
        slot.activeGradient.opacity = active ? 1.0 : 0.0

        // Top semantic color accent capsule bar (always clearly visible!)
        let barH: CGFloat = active ? 5.5 : 3.5
        let barW = max(10, rect.width - 24)
        slot.topBar.frame = CGRect(x: 12, y: 9, width: barW, height: barH)
        slot.topBar.cornerRadius = barH * 0.5
        slot.topBar.backgroundColor = accent.withAlphaComponent(active ? 1.0 : (isDarkMode ? 0.78 : 0.88)).cgColor

        // Bottom lane label
        if active {
            slot.label.foregroundColor = isDarkMode
                ? UIColor.white.cgColor
                : UIColor(red: 0.07, green: 0.10, blue: 0.16, alpha: 1.0).cgColor
        } else {
            slot.label.foregroundColor = accent.withAlphaComponent(0.92).cgColor
        }

        // Multi-finger reference counter badge (`×2`, `×3`)
        if fingerCount > 1 {
            slot.countLabel.isHidden = false
            slot.countLabel.string = "×\(fingerCount)"
            slot.countLabel.foregroundColor = isDarkMode ? UIColor.white.cgColor : UIColor.black.cgColor
        } else {
            slot.countLabel.isHidden = true
        }
    }
}

struct GroundKeysOverlay: UIViewRepresentable {
    let engine: TouchEngine
    let hasPhoto: Bool
    let layoutSignature: Int

    func makeUIView(context: Context) -> GroundKeysCanvasView {
        let v = GroundKeysCanvasView()
        v.engine = engine
        v.hasPhotoBackground = hasPhoto
        v.isDarkMode = (v.traitCollection.userInterfaceStyle == .dark)
        v.syncAllInstant()
        return v
    }

    func updateUIView(_ uiView: GroundKeysCanvasView, context: Context) {
        uiView.engine = engine
        uiView.hasPhotoBackground = hasPhoto
        uiView.isDarkMode = (uiView.traitCollection.userInterfaceStyle == .dark)
        uiView.syncAllInstant()
    }
}
