import SwiftUI
import UIKit

/// Pure UIKit raw multi-touch overlay (`isMultipleTouchEnabled = true`),
/// bypassing SwiftUI gesture recognizers for sub-millisecond arcade touch tracking.
final class RawMultiTouchUIView: UIView {
    var engine: TouchEngine?
    var isInputDisabled: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isExclusiveTouch = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isInputDisabled, let engine = engine else { return }
        for touch in touches {
            engine.handleTouchBegan(id: ObjectIdentifier(touch), point: touch.location(in: self))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isInputDisabled, let engine = engine else { return }
        for touch in touches {
            engine.handleTouchMoved(id: ObjectIdentifier(touch), point: touch.location(in: self))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let engine = engine else { return }
        for touch in touches {
            engine.handleTouchEndedOrCancelled(id: ObjectIdentifier(touch))
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let engine = engine else { return }
        for touch in touches {
            engine.handleTouchEndedOrCancelled(id: ObjectIdentifier(touch))
        }
    }
}

struct RawMultiTouchOverlay: UIViewRepresentable {
    let engine: TouchEngine
    let isDisabled: Bool

    func makeUIView(context: Context) -> RawMultiTouchUIView {
        let view = RawMultiTouchUIView()
        view.engine = engine
        view.isInputDisabled = isDisabled
        return view
    }

    func updateUIView(_ uiView: RawMultiTouchUIView, context: Context) {
        uiView.engine = engine
        uiView.isInputDisabled = isDisabled
    }
}

/// Dedicated pure-UIKit state machine for the `⚙ 设置` trigger button:
/// - Strictly OPEN-ONLY (never toggles!)
/// - Supports BOTH 450ms long-press (with 28pt jitter tolerance) AND 350ms double-tap
/// - Cancels all timers immediately upon open and absorbs the lifting finger
final class GearTriggerUIView: UIView {
    var isDrawerOpen: Bool = false {
        didSet {
            if isDrawerOpen {
                cancelAllTimersAndReset()
            }
        }
    }
    var onOpenSettings: (() -> Void)?

    private var activeTouchId: ObjectIdentifier?
    private var downPoint: CGPoint = .zero
    private var consumedByLongPress: Bool = false
    private var awaitingSecondTap: Bool = false
    private var longPressWorkItem: DispatchWorkItem?
    private var doubleTapWorkItem: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func cancelAllTimersAndReset() {
        longPressWorkItem?.cancel()
        longPressWorkItem = nil
        doubleTapWorkItem?.cancel()
        doubleTapWorkItem = nil
        activeTouchId = nil
        consumedByLongPress = false
        awaitingSecondTap = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isDrawerOpen, let touch = touches.first else { return }
        let id = ObjectIdentifier(touch)
        guard activeTouchId == nil || activeTouchId == id else { return }

        longPressWorkItem?.cancel()
        activeTouchId = id
        downPoint = touch.location(in: self)
        consumedByLongPress = false

        let item = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isDrawerOpen, self.activeTouchId == id else { return }
            self.consumedByLongPress = true
            self.activeTouchId = nil
            self.awaitingSecondTap = false
            self.doubleTapWorkItem?.cancel()
            self.doubleTapWorkItem = nil
            self.onOpenSettings?()
        }
        longPressWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: item)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isDrawerOpen, !consumedByLongPress, let touch = touches.first else { return }
        let id = ObjectIdentifier(touch)
        guard id == activeTouchId else { return }

        let pt = touch.location(in: self)
        let dist = hypot(pt.x - downPoint.x, pt.y - downPoint.y)
        if dist > 28.0 {
            longPressWorkItem?.cancel()
            longPressWorkItem = nil
            activeTouchId = nil
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let id = ObjectIdentifier(touch)

        if consumedByLongPress {
            // Absorb lift of finger that triggered long-press open
            consumedByLongPress = false
            longPressWorkItem?.cancel()
            longPressWorkItem = nil
            doubleTapWorkItem?.cancel()
            doubleTapWorkItem = nil
            activeTouchId = nil
            awaitingSecondTap = false
            return
        }

        guard id == activeTouchId else { return }
        longPressWorkItem?.cancel()
        longPressWorkItem = nil
        activeTouchId = nil

        guard !isDrawerOpen else { return }

        if awaitingSecondTap {
            doubleTapWorkItem?.cancel()
            doubleTapWorkItem = nil
            awaitingSecondTap = false
            onOpenSettings?()
        } else {
            awaitingSecondTap = true
            doubleTapWorkItem?.cancel()
            let resetItem = DispatchWorkItem { [weak self] in
                self?.awaitingSecondTap = false
            }
            doubleTapWorkItem = resetItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: resetItem)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        longPressWorkItem?.cancel()
        longPressWorkItem = nil
        activeTouchId = nil
        consumedByLongPress = false
    }
}

struct GearTriggerHitArea: UIViewRepresentable {
    let isDrawerOpen: Bool
    let onOpenSettings: () -> Void

    func makeUIView(context: Context) -> GearTriggerUIView {
        let v = GearTriggerUIView()
        v.isDrawerOpen = isDrawerOpen
        v.onOpenSettings = onOpenSettings
        return v
    }

    func updateUIView(_ uiView: GearTriggerUIView, context: Context) {
        uiView.isDrawerOpen = isDrawerOpen
        uiView.onOpenSettings = onOpenSettings
    }
}

/// Pure UIKit fresh-tap detector (used for drawer close `✕` and left backdrop):
/// ONLY fires on a genuine new `touchesBegan` -> `touchesEnded` of the SAME touch after cooldown!
final class FreshTapUIView: UIView {
    var canTrigger: Bool = false
    var onFreshTap: (() -> Void)?

    private var downTouchId: ObjectIdentifier?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard canTrigger, let touch = touches.first else { return }
        downTouchId = ObjectIdentifier(touch)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let id = ObjectIdentifier(touch)
        if canTrigger, id == downTouchId {
            downTouchId = nil
            onFreshTap?()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        downTouchId = nil
    }
}

struct FreshTapHitArea: UIViewRepresentable {
    let canTrigger: Bool
    let onFreshTap: () -> Void

    func makeUIView(context: Context) -> FreshTapUIView {
        let v = FreshTapUIView()
        v.canTrigger = canTrigger
        v.onFreshTap = onFreshTap
        return v
    }

    func updateUIView(_ uiView: FreshTapUIView, context: Context) {
        uiView.canTrigger = canTrigger
        uiView.onFreshTap = onFreshTap
    }
}

/// Pure UIKit press-hold hit area for `ESC` and `R` function keys
final class HoldButtonUIView: UIView {
    var isEnabledInput: Bool = true
    var onStateChange: ((Bool) -> Void)?

    private var activeId: ObjectIdentifier?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isEnabledInput, let touch = touches.first else { return }
        activeId = ObjectIdentifier(touch)
        onStateChange?(true)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, ObjectIdentifier(touch) == activeId else { return }
        activeId = nil
        onStateChange?(false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if activeId != nil {
            activeId = nil
            onStateChange?(false)
        }
    }
}

struct HoldButtonHitArea: UIViewRepresentable {
    let isEnabled: Bool
    let onStateChange: (Bool) -> Void

    func makeUIView(context: Context) -> HoldButtonUIView {
        let v = HoldButtonUIView()
        v.isEnabledInput = isEnabled
        v.onStateChange = onStateChange
        return v
    }

    func updateUIView(_ uiView: HoldButtonUIView, context: Context) {
        uiView.isEnabledInput = isEnabled
        uiView.onStateChange = onStateChange
    }
}
