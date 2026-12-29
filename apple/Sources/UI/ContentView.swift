import SwiftUI
import UIKit

/// Dynamic UIColor-backed arcade semantics driven strictly by UIWindow's UITraitCollection
/// (no manual `isDark` SwiftUI state variables -> zero staggered theme transitions).
private enum DynamicArcadeColors {
    static let cyan = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.0, green: 0.94, blue: 1.0, alpha: 1.0)
            : UIColor(red: 0.0, green: 0.48, blue: 0.56, alpha: 1.0)
    })

    static let magenta = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.165, blue: 0.52, alpha: 1.0)
            : UIColor(red: 0.78, green: 0.09, blue: 0.37, alpha: 1.0)
    })

    static let backdropTop = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.03, green: 0.04, blue: 0.07, alpha: 1.0)
            : UIColor(red: 0.905, green: 0.925, blue: 0.955, alpha: 1.0)
    })

    static let backdropMid = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.05, green: 0.06, blue: 0.11, alpha: 1.0)
            : UIColor(red: 0.885, green: 0.910, blue: 0.945, alpha: 1.0)
    })

    static let backdropBottom = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.025, green: 0.03, blue: 0.055, alpha: 1.0)
            : UIColor(red: 0.910, green: 0.930, blue: 0.958, alpha: 1.0)
    })

    static func skyCardFill(hasPhoto: Bool) -> Color {
        Color(uiColor: UIColor { tc in
            if tc.userInterfaceStyle == .dark {
                return hasPhoto
                    ? UIColor(red: 0.06, green: 0.08, blue: 0.14, alpha: 0.36)
                    : UIColor(red: 0.09, green: 0.12, blue: 0.19, alpha: 0.80)
            } else {
                return hasPhoto
                    ? UIColor(white: 1.0, alpha: 0.38)
                    : UIColor(white: 1.0, alpha: 0.84)
            }
        })
    }

    static func skyCardIdleBorder(hasPhoto: Bool) -> Color {
        Color(uiColor: UIColor { tc in
            if tc.userInterfaceStyle == .dark {
                return UIColor(white: 1.0, alpha: hasPhoto ? 0.26 : 0.20)
            } else {
                return UIColor(white: 0.0, alpha: hasPhoto ? 0.20 : 0.14)
            }
        })
    }

    static func skyCardShadow(hasPhoto: Bool) -> Color {
        Color(uiColor: UIColor { tc in
            if tc.userInterfaceStyle == .dark {
                return .clear
            } else {
                return UIColor(white: 0.0, alpha: hasPhoto ? 0.04 : 0.07)
            }
        })
    }

    static func photoOverlayFollowTheme(opacity: Double) -> Color {
        Color(uiColor: UIColor { tc in
            if tc.userInterfaceStyle == .dark {
                return UIColor(red: 0.027, green: 0.035, blue: 0.055, alpha: opacity)
            } else {
                return UIColor(red: 0.96, green: 0.97, blue: 0.99, alpha: opacity)
            }
        })
    }
}

struct ContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @ObservedObject var server: PadTcpServer
    @ObservedObject var engine: TouchEngine
    @ObservedObject var bgStore: BackgroundImageStore

    // Persisted theme & 4-parameter custom photo background
    @AppStorage("v2_theme_mode") private var themeMode: Int = 0
    @AppStorage("v2_has_custom_bg") private var hasCustomBg: Bool = false
    @AppStorage("v2_bg_overlay_opacity") private var bgOverlayOpacity: Double = 0.45
    @AppStorage("v2_bg_overlay_tint") private var bgOverlayTint: Int = 0
    @AppStorage("v2_bg_blur_radius") private var bgBlurRadius: Double = 6.0
    @AppStorage("v2_bg_fill_mode") private var bgFillMode: Int = 0
    @AppStorage("v2_bg_align_mode") private var bgAlignMode: Int = 1

    @State private var isSettingsOpen: Bool = false
    @State private var closeCooldownActive: Bool = false
    @State private var cooldownWorkItem: DispatchWorkItem?

    private let statusBarHeight: CGFloat = 46
    private let drawerSpring = Animation.spring(response: 0.34, dampingFraction: 0.88)

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            // Reserve >= 28pt below physical top edge (and shift further down if system status bar appears)
            let topSafeBuffer = max(geo.safeAreaInsets.top + 6, 28)
            // Shift top-right controls >= 68pt inward to avoid iPadOS Control Center pull-down corner
            let rightCornerClearance = max(geo.safeAreaInsets.trailing, 12) + 56
            let leftClearance = max(geo.safeAreaInsets.leading, 12) + 12
            let effectiveTopBar = engine.settings.showStatusBar
                ? (topSafeBuffer + statusBarHeight)
                : topSafeBuffer
            let hasPhoto = hasCustomBg && bgStore.cachedImage != nil

            // Full-height right floating drawer width: ~360-380pt on iPad landscape, adaptive on iPhone
            let drawerWidth: CGFloat = horizontalSizeClass == .regular
                ? min(380, max(360, size.width * 0.33))
                : min(350, max(296, size.width * 0.56))

            let _ = engine.updateLayout(size: size, topBarHeight: effectiveTopBar)

            ZStack {
                // 0. Static Bottommost Background (Custom Photo Wallpaper OR Dynamic Light/Dark Backdrop)
                if hasPhoto, let bgImage = bgStore.cachedImage {
                    CustomPhotoBackdropView(
                        image: bgImage,
                        size: size,
                        blurRadius: bgBlurRadius,
                        overlayOpacity: bgOverlayOpacity,
                        overlayTint: bgOverlayTint,
                        fillMode: bgFillMode,
                        alignMode: bgAlignMode
                    )
                    .ignoresSafeArea()
                } else {
                    nativeBackdrop
                }

                // 1. Arcade Playfield: Sky Track Card + Zero-Lag UIKit/CALayer 6K Ground Keys
                let skyRect = engine.skyTrackRect
                let layoutSig = Int(size.width)
                    ^ (Int(size.height) << 12)
                    ^ Int(engine.settings.skyRatio * 1000)
                    ^ Int(engine.settings.edgeDeadzonePt * 10)
                    ^ Int(engine.settings.keyGapPt * 10)
                    ^ (engine.settings.showStatusBar ? 1 : 0)

                ZStack {
                    SkyTrackCardView(
                        engine: engine,
                        rect: skyRect,
                        isActive: engine.isSliderActive,
                        hasPhoto: hasPhoto
                    )
                    .frame(width: skyRect.width, height: skyRect.height)
                    .position(x: skyRect.midX, y: skyRect.midY)

                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    .clear,
                                    DynamicArcadeColors.cyan.opacity(0.65),
                                    DynamicArcadeColors.magenta.opacity(0.65),
                                    .clear
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: skyRect.width, height: 1.5)
                        .position(x: skyRect.midX, y: engine.splitY)

                    // 0ms instantaneous CALayer 6K keys (never triggers SwiftUI layout rebuilds on tap!)
                    GroundKeysOverlay(
                        engine: engine,
                        hasPhoto: hasPhoto,
                        layoutSignature: layoutSig
                    )
                    .frame(width: size.width, height: size.height)
                }
                .zIndex(1)

                // Deadzone dashed guide preview while Settings Drawer is open (strictly below status bar)
                if isSettingsOpen {
                    DeadzoneGuideOverlay(playable: engine.playableRect, canvas: size)
                        .allowsHitTesting(false)
                        .zIndex(2)
                }

                // 2. Raw UIKit Multi-Touch Capture Layer (zero SwiftUI gesture latency)
                RawMultiTouchOverlay(engine: engine, isDisabled: isSettingsOpen)
                    .frame(width: size.width, height: size.height)
                    .zIndex(3)

                // 3. Floating Top Control Bar (independent static interactive Liquid Glass capsules)
                VStack(spacing: 0) {
                    Spacer().frame(height: topSafeBuffer)
                    if engine.settings.showStatusBar {
                        topStatusBar(
                            leftClearance: leftClearance,
                            rightCornerClearance: rightCornerClearance
                        )
                        .frame(height: statusBarHeight)
                    } else {
                        HStack {
                            Spacer()
                            gearButtonView()
                                .padding(.trailing, rightCornerClearance)
                        }
                        .padding(.top, 4)
                    }
                    Spacer()
                }
                .zIndex(5)

                // 4. Transparent Tap-to-Close Backdrop (no dim haze over 6K keys, no left-edge ghosting)
                if isSettingsOpen {
                    FreshTapHitArea(canTrigger: !closeCooldownActive, onFreshTap: closeSettings)
                        .frame(width: size.width, height: size.height)
                        .ignoresSafeArea()
                        .zIndex(15)
                }

                // 5. Full-Height Right Floating Sliding Liquid Glass Drawer (symmetric spring enter/exit)
                ZStack(alignment: .trailing) {
                    if isSettingsOpen {
                        SettingsDrawerView(
                            settings: Binding(
                                get: { engine.settings },
                                set: { engine.updateSettings($0) }
                            ),
                            bgStore: bgStore,
                            drawerWidth: drawerWidth,
                            canClose: !closeCooldownActive,
                            onPreviewHaptic: { level in
                                engine.haptics.triggerKey(strength: level)
                            },
                            onReset: {
                                engine.updateSettings(.defaults)
                            },
                            onClose: closeSettings
                        )
                        .padding(.top, 12)
                        .padding(.bottom, 12)
                        .padding(.trailing, max(12, geo.safeAreaInsets.trailing))
                        .transition(.move(edge: .trailing))
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .trailing)
                .zIndex(20)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            ThemeWindowSync.apply(themeMode: themeMode)
        }
    }

    private var nativeBackdrop: some View {
        LinearGradient(
            colors: [
                DynamicArcadeColors.backdropTop,
                DynamicArcadeColors.backdropMid,
                DynamicArcadeColors.backdropBottom
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    // Strictly OPEN-ONLY (never toggles) with 350ms anti-mistouch close cooldown
    private func openSettings() {
        guard !isSettingsOpen else { return }
        engine.clearAllTouches()
        cooldownWorkItem?.cancel()
        closeCooldownActive = true

        withAnimation(drawerSpring) {
            isSettingsOpen = true
        }

        let item = DispatchWorkItem {
            closeCooldownActive = false
        }
        cooldownWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    // Strictly CLOSE-ONLY with identical symmetric spring exit animation
    private func closeSettings() {
        guard isSettingsOpen, !closeCooldownActive else { return }
        cooldownWorkItem?.cancel()
        cooldownWorkItem = nil

        withAnimation(drawerSpring) {
            isSettingsOpen = false
        }
    }

    @ViewBuilder
    private func topStatusBar(
        leftClearance: CGFloat,
        rightCornerClearance: CGFloat
    ) -> some View {
        // Deliberately NOT wrapped in GlassEffectContainer so ESC / R / 设置 maintain independent
        // static Liquid Glass identities and never swallow sibling nodes.
        HStack(spacing: 10) {
            // Left floating status capsule
            HStack(spacing: 8) {
                Circle()
                    .fill(server.isConnected ? Color.green : (server.isListening ? Color.orange : Color.red))
                    .frame(width: 8, height: 8)

                Text(statusText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()

                Text("·")
                    .foregroundStyle(.tertiary)

                Text(server.localIps)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .passiveGlassCapsule()

            Spacer(minLength: 10)

            // Right floating independent static interactive Liquid Glass buttons
            HStack(spacing: 10) {
                funcKeyButton(label: "ESC", minWidth: 56, accent: DynamicArcadeColors.magenta) {
                    engine.pulseFunctionKey(esc: true)
                }

                funcKeyButton(label: "R", minWidth: 46, accent: DynamicArcadeColors.cyan) {
                    engine.pulseFunctionKey(r: true)
                }

                gearButtonView()
            }
        }
        .padding(.leading, leftClearance)
        .padding(.trailing, rightCornerClearance)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var statusText: String {
        if server.isConnected {
            let rtt: String
            if server.rttMs < 0 {
                rtt = "-- ms"
            } else if server.rttMs == 0 {
                rtt = "<1ms"
            } else {
                rtt = "\(server.rttMs)ms"
            }
            return "已连接 · \(rtt)"
        }
        return server.isListening ? "等待 PC 连接 (:23333)" : "服务未就绪"
    }

    @ViewBuilder
    private func funcKeyButton(
        label: String,
        minWidth: CGFloat,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            guard !isSettingsOpen else { return }
            action()
        } label: {
            Text(label)
                .font(.system(size: 12.5, weight: .bold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 14)
                .frame(minWidth: minWidth, minHeight: 36)
        }
        .buttonStyle(StaticGlassPillButtonStyle(accent: accent))
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private func gearButtonView() -> some View {
        Button(action: openSettings) {
            HStack(spacing: 5) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .semibold))
                Text("设置")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 14)
            .frame(minWidth: 76, minHeight: 36)
        }
        .buttonStyle(StaticGlassPillButtonStyle(accent: DynamicArcadeColors.cyan))
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// Pure native SwiftUI ButtonStyle with a 100% STATIC outer `.glassEffect(.regular.interactive(), in: Capsule())`.
private struct StaticGlassPillButtonStyle: ButtonStyle {
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? accent : Color.primary)
            .background(
                Capsule().fill(accent.opacity(configuration.isPressed ? 0.20 : 0.0))
            )
            .contentShape(Capsule())
            .staticInteractiveGlassCapsule()
    }
}

private struct CustomPhotoBackdropView: View {
    let image: UIImage
    let size: CGSize
    let blurRadius: Double
    let overlayOpacity: Double
    let overlayTint: Int
    let fillMode: Int
    let alignMode: Int

    private var alignment: Alignment {
        switch alignMode {
        case 0: return .top
        case 2: return .bottom
        default: return .center
        }
    }

    private var overlayColor: Color {
        switch overlayTint {
        case 1:
            return Color(red: 0.027, green: 0.035, blue: 0.055).opacity(overlayOpacity)
        case 2:
            return Color(red: 0.96, green: 0.97, blue: 0.99).opacity(overlayOpacity)
        default:
            return DynamicArcadeColors.photoOverlayFollowTheme(opacity: overlayOpacity)
        }
    }

    var body: some View {
        ZStack {
            Group {
                if fillMode == 1 {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: size.width, height: size.height, alignment: alignment)
                } else if fillMode == 2 {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: size.width, height: size.height)
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height, alignment: alignment)
                        .clipped()
                }
            }
            .blur(radius: CGFloat(max(0, blurRadius)))

            if overlayOpacity > 0 {
                overlayColor
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

private struct SkyTrackCardView: View {
    let engine: TouchEngine
    let rect: CGRect
    let isActive: Bool
    let hasPhoto: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        ZStack {
            // Isolated CADisplayLink 60/120Hz CoreGraphics beam & ruler renderer
            SkyTrackBeamOverlay(
                engine: engine,
                trackOriginX: rect.minX,
                isActive: isActive
            )

            VStack {
                Text("SKY TRACK · RELATIVE X")
                    .font(.system(size: 11.5, weight: .bold))
                    .tracking(2.8)
                    .foregroundStyle(isActive ? DynamicArcadeColors.cyan : Color.secondary)
                    .opacity(isActive ? 0.85 : 0.55)
                    .padding(.top, 10)
                Spacer()
            }
        }
        .background(DynamicArcadeColors.skyCardFill(hasPhoto: hasPhoto), in: shape)
        .overlay(
            shape.strokeBorder(
                isActive ? DynamicArcadeColors.cyan : DynamicArcadeColors.skyCardIdleBorder(hasPhoto: hasPhoto),
                lineWidth: isActive ? 1.8 : 1.0
            )
        )
        .shadow(
            color: DynamicArcadeColors.skyCardShadow(hasPhoto: hasPhoto),
            radius: 6,
            x: 0,
            y: 2
        )
    }
}

private struct DeadzoneGuideOverlay: View {
    let playable: CGRect
    let canvas: CGSize

    var body: some View {
        Canvas { ctx, size in
            // Only shade deadzone strips around the playfield (never overlapping top status bar capsules!)
            let shade = DynamicArcadeColors.magenta.opacity(0.16)
            let fieldTop = playable.minY
            let fieldHeight = max(0, size.height - fieldTop)
            ctx.fill(Path(CGRect(x: 0, y: fieldTop, width: playable.minX, height: fieldHeight)), with: .color(shade))
            ctx.fill(Path(CGRect(x: playable.maxX, y: fieldTop, width: max(0, size.width - playable.maxX), height: fieldHeight)), with: .color(shade))
            ctx.fill(Path(CGRect(x: playable.minX, y: playable.maxY, width: playable.width, height: max(0, size.height - playable.maxY))), with: .color(shade))

            ctx.stroke(
                Path(playable),
                with: .color(DynamicArcadeColors.magenta.opacity(0.88)),
                style: StrokeStyle(lineWidth: 1.6, dash: [8, 6])
            )
        }
        .frame(width: canvas.width, height: canvas.height)
    }
}
