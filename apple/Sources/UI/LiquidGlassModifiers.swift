import SwiftUI
import UIKit

extension View {
    /// Completely static interactive Liquid Glass capsule for floating top-bar controls (`ESC`, `R`, `⚙ 设置`).
    /// - iOS/iPadOS 26.0+: Pure static `.glassEffect(.regular.interactive(), in: Capsule())`
    ///   (no dynamic tint, no extra GlassEffectContainer, no artificial border).
    /// - iOS 15–18 fallback (e.g. iPhone 13 iOS 17.4.1): `.background(.ultraThinMaterial, in: Capsule())`.
    @ViewBuilder
    func staticInteractiveGlassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
        #else
        self.background(.ultraThinMaterial, in: Capsule())
        #endif
    }

    /// Static floating Liquid Glass capsule for the top-left status pill.
    /// - iOS/iPadOS 26.0+: Pure static `.glassEffect(.regular, in: Capsule())`.
    /// - iOS 15–18 fallback: `.background(.ultraThinMaterial, in: Capsule())`.
    @ViewBuilder
    func passiveGlassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
        #else
        self.background(.ultraThinMaterial, in: Capsule())
        #endif
    }

    /// Single-layer native Liquid Glass surface for the full-height right floating settings drawer.
    /// - Stationary (does not scroll), providing true real-time backdrop refraction & blur.
    /// - iOS/iPadOS 26.0+: Pure `.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))`
    ///   with NO extra material underneath, NO artificial strokeBorder, and NO outer `.clipShape(...)`.
    /// - iOS 15–18 fallback: `.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))`.
    @ViewBuilder
    func floatingGlassDrawerSurface(cornerRadius: CGFloat = 26) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
        #endif
    }

    /// Static crystal-clear interactive Liquid Glass circle for the stationary non-scrolling `✕` header button.
    @ViewBuilder
    func innerClearGlassCircle() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.clear.interactive(), in: Circle())
        } else {
            self.background(.thinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color(uiColor: .separator).opacity(0.32), lineWidth: 0.75))
        }
        #else
        self.background(.thinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(Color(uiColor: .separator).opacity(0.32), lineWidth: 0.75))
        #endif
    }

    /// Lightweight luminous specular glass card for scrolling sections inside the drawer `ScrollView`.
    /// - Deliberately uses ZERO `.glassEffect()` so ScrollView scrolling & rubber-band bounce run at
    ///   rock-solid 120Hz with zero backdrop-resampling ghosting or gray/white split lines.
    /// - Layers a static UITraitCollection-backed translucent luminous fill + subtle top-to-bottom
    ///   specular white rim highlight directly over the outer drawer's real Liquid Glass.
    @ViewBuilder
    func luminousScrollingGlassCard(cornerRadius: CGFloat = 20) -> some View {
        let sectionShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let cardFill = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.115)
                : UIColor.white.withAlphaComponent(0.62)
        })
        let rimTop = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.16)
                : UIColor.white.withAlphaComponent(0.75)
        })
        let rimBottom = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.05)
                : UIColor.white.withAlphaComponent(0.25)
        })

        self
            .background(cardFill, in: sectionShape)
            .overlay(
                sectionShape.strokeBorder(
                    LinearGradient(
                        colors: [rimTop, rimBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
    }

    /// Lightweight luminous specular capsule surface for scrolling action buttons inside `ScrollView`
    /// (zero `.glassEffect()` nesting, 100% trait-synced dynamic fill & specular rim).
    @ViewBuilder
    func luminousScrollingCapsuleSurface(tintWash: Color? = nil) -> some View {
        let capsuleFill = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.10)
                : UIColor.white.withAlphaComponent(0.56)
        })
        let rimTop = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.18)
                : UIColor.white.withAlphaComponent(0.80)
        })
        let rimBottom = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.06)
                : UIColor.white.withAlphaComponent(0.30)
        })

        self
            .background {
                ZStack {
                    Capsule().fill(capsuleFill)
                    if let tintWash = tintWash {
                        Capsule().fill(tintWash)
                    }
                }
            }
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [rimTop, rimBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
    }
}
