import SwiftUI
import PhotosUI
import UIKit

/// Dynamic UIColor-backed semantic palette driven directly by UIWindow's UITraitCollection
/// (zero manual `isDark ? ... : ...` SwiftUI state checks -> 100% synchronized Light/Dark transitions).
private enum DrawerDynamicColors {
    // 1. 背景遮罩浓度：湖蓝 / 青色 (Teal / Cyan)
    static let sliderOverlayCyan = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.00, green: 0.88, blue: 0.96, alpha: 1.0)
            : UIColor(red: 0.00, green: 0.48, blue: 0.56, alpha: 1.0)
    })

    // 2. 背景模糊强度：紫罗兰 / 靛紫 (Indigo / Purple)
    static let sliderBlurIndigo = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.68, green: 0.52, blue: 1.00, alpha: 1.0)
            : UIColor(red: 0.42, green: 0.24, blue: 0.82, alpha: 1.0)
    })

    // 3. 上下区比例（天空轨 / 6K）：天蓝 / 蔚蓝 (Azure Blue)
    static let sliderRatioBlue = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.24, green: 0.68, blue: 1.00, alpha: 1.0)
            : UIColor(red: 0.04, green: 0.42, blue: 0.86, alpha: 1.0)
    })

    // 4. 防误触死区：玫红 / 洋红 (Magenta / Rose)
    static let sliderDeadzoneMagenta = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 1.00, green: 0.24, blue: 0.56, alpha: 1.0)
            : UIColor(red: 0.82, green: 0.10, blue: 0.40, alpha: 1.0)
    })

    // 5. 按键间距（6K 轨距）：琥珀橙 (Amber Orange)
    static let sliderGapOrange = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 1.00, green: 0.66, blue: 0.16, alpha: 1.0)
            : UIColor(red: 0.84, green: 0.42, blue: 0.00, alpha: 1.0)
    })

    // Subtle primary CTA glass inner wash (stays light & crisp in both light & dark modes)
    static let primaryCtaWash = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.00, green: 0.84, blue: 0.94, alpha: 0.18)
            : UIColor(red: 0.00, green: 0.52, blue: 0.62, alpha: 0.12)
    })

    static let destructiveWash = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 1.00, green: 0.28, blue: 0.36, alpha: 0.12)
            : UIColor(red: 0.86, green: 0.14, blue: 0.22, alpha: 0.08)
    })

    static let destructiveText = Color(uiColor: UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 1.00, green: 0.36, blue: 0.44, alpha: 1.0)
            : UIColor(red: 0.80, green: 0.10, blue: 0.20, alpha: 1.0)
    })

    static let subtleSeparator = Color(uiColor: .separator)
}

/// Lightweight specular capsule ButtonStyle for scrolling buttons inside `ScrollView`:
/// zero `.glassEffect()` nesting, with crisp `0.97` micro-elastic press feedback.
private struct LuminousGlassCapsuleButtonStyle: ButtonStyle {
    var tintWash: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Capsule())
            .luminousScrollingCapsuleSurface(tintWash: tintWash)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Fallback PHPicker wrapper for iOS 15.x where SwiftUI `PhotosPicker` (iOS 16+) is unavailable.
struct LegacyPhotoPickerSheet: UIViewControllerRepresentable {
    let onPickedData: (Data?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPickedData: onPickedData)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPickedData: (Data?) -> Void

        init(onPickedData: @escaping (Data?) -> Void) {
            self.onPickedData = onPickedData
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else {
                onPickedData(nil)
                return
            }
            provider.loadObject(ofClass: UIImage.self) { obj, _ in
                let data = (obj as? UIImage)?.jpegData(compressionQuality: 0.95)
                DispatchQueue.main.async {
                    self.onPickedData(data)
                }
            }
        }
    }
}

/// Full-height right floating sliding Liquid Glass settings drawer:
/// - Lives inside the main `UIWindow` so switching Light/Dark updates 100% in sync with playfield & top bar.
/// - Outer stationary `.floatingGlassDrawerSurface(cornerRadius: 26)` + stationary header `.innerClearGlassCircle()`.
/// - ZERO `.glassEffect()` inside `ScrollView`: scrolling section cards & buttons use lightweight luminous
///   specular glass surfaces over the outer real Liquid Glass for butter-smooth 120Hz scrolling with zero ghosting.
/// - 5 distinct high-contrast dynamic `.tint` colors across the 5 pure native SwiftUI `Slider`s.
struct SettingsDrawerView: View {
    @Binding var settings: PadSettings
    @ObservedObject var bgStore: BackgroundImageStore

    // Persisted theme & 4-parameter custom photo background
    @AppStorage("v2_theme_mode") private var themeMode: Int = 0
    @AppStorage("v2_has_custom_bg") private var hasCustomBg: Bool = false
    @AppStorage("v2_bg_overlay_opacity") private var bgOverlayOpacity: Double = 0.45
    @AppStorage("v2_bg_overlay_tint") private var bgOverlayTint: Int = 0
    @AppStorage("v2_bg_blur_radius") private var bgBlurRadius: Double = 6.0
    @AppStorage("v2_bg_fill_mode") private var bgFillMode: Int = 0
    @AppStorage("v2_bg_align_mode") private var bgAlignMode: Int = 1

    @State private var showLegacyPicker: Bool = false

    let drawerWidth: CGFloat
    let canClose: Bool
    let onPreviewHaptic: (Int) -> Void
    let onReset: () -> Void
    let onClose: () -> Void

    private struct HapticOption: Identifiable {
        let id: Int
        let label: String
    }

    private static let hapticOptions: [HapticOption] = [
        HapticOption(id: 1, label: "轻柔"),
        HapticOption(id: 2, label: "适中"),
        HapticOption(id: 3, label: "强劲")
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Fixed Non-Scrolling Header (stationary native Liquid Glass `✕` button)
            HStack(spacing: 10) {
                Capsule()
                    .fill(DrawerDynamicColors.sliderOverlayCyan)
                    .frame(width: 4, height: 18)

                Text("面板设置 · v2.027")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                Button {
                    guard canClose else { return }
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .innerClearGlassCircle()
                .disabled(!canClose)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Rectangle()
                .fill(DrawerDynamicColors.subtleSeparator.opacity(0.45))
                .frame(height: 0.5)
                .padding(.horizontal, 18)

            // Scrollable Settings Body (ZERO nested `.glassEffect()` inside -> butter-smooth 120Hz scroll & bounce)
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    // ==================== 1. 外观主题 ====================
                    sectionCard(title: "外观主题", accent: DrawerDynamicColors.sliderOverlayCyan) {
                        Picker("外观主题", selection: Binding(
                            get: { themeMode },
                            set: { newValue in
                                guard newValue != themeMode else { return }
                                themeMode = newValue
                                ThemeWindowSync.apply(themeMode: newValue)
                            }
                        )) {
                            Text("跟随系统").tag(0)
                            Text("浅色").tag(1)
                            Text("深色").tag(2)
                        }
                        .pickerStyle(.segmented)
                    }

                    // ==================== 2. 自定义背景（4 项全参数） ====================
                    sectionCard(title: "自定义背景", accent: DrawerDynamicColors.sliderDeadzoneMagenta) {
                        HStack(spacing: 12) {
                            Group {
                                if hasCustomBg, let thumb = bgStore.cachedImage {
                                    Image(uiImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    ZStack {
                                        Color(uiColor: .secondarySystemFill)
                                        Image(systemName: "photo")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .frame(width: 56, height: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(hasCustomBg && bgStore.cachedImage != nil ? "已启用自定义照片壁纸" : "当前使用原生背景")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("本地缩放保存，零触控帧率损耗")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        // Lightweight luminous specular capsule buttons (zero scrolling `.glassEffect()` nesting)
                        HStack(spacing: 10) {
                            if #available(iOS 16.0, *) {
                                ModernPhotoPickerButton { data in
                                    bgStore.importImageData(data) { ok in
                                        if ok { hasCustomBg = true }
                                    }
                                }
                            } else {
                                Button {
                                    showLegacyPicker = true
                                } label: {
                                    Text("选择照片")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(DrawerDynamicColors.sliderOverlayCyan)
                                        .frame(maxWidth: .infinity, minHeight: 36)
                                }
                                .buttonStyle(LuminousGlassCapsuleButtonStyle(tintWash: DrawerDynamicColors.primaryCtaWash))
                            }

                            Button {
                                bgOverlayOpacity = 0.45
                                bgOverlayTint = 0
                                bgBlurRadius = 6.0
                                bgFillMode = 0
                                bgAlignMode = 1
                            } label: {
                                Text("重置背景参数")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                            }
                            .buttonStyle(LuminousGlassCapsuleButtonStyle())
                        }

                        if hasCustomBg {
                            Button(role: .destructive) {
                                bgStore.clearPhoto()
                                hasCustomBg = false
                            } label: {
                                Text("清除照片（恢复原生背景）")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(DrawerDynamicColors.destructiveText)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                            }
                            .buttonStyle(LuminousGlassCapsuleButtonStyle(tintWash: DrawerDynamicColors.destructiveWash))
                        }

                        // Slider 1: 背景遮罩浓度 -> 湖蓝 / 青色
                        sliderBlock(
                            title: "背景遮罩浓度",
                            valueText: "\(Int((bgOverlayOpacity * 100).rounded()))%",
                            value: $bgOverlayOpacity,
                            range: 0.0...1.0,
                            step: 0.01,
                            tint: DrawerDynamicColors.sliderOverlayCyan
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("遮罩色调")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Picker("遮罩色调", selection: $bgOverlayTint) {
                                Text("跟随主题").tag(0)
                                Text("纯黑压暗").tag(1)
                                Text("柔白提亮").tag(2)
                            }
                            .pickerStyle(.segmented)
                        }

                        // Slider 2: 背景模糊强度 -> 紫罗兰 / 靛紫
                        sliderBlock(
                            title: "背景模糊强度",
                            valueText: "\(Int(bgBlurRadius.rounded()))",
                            value: $bgBlurRadius,
                            range: 0.0...25.0,
                            step: 1.0,
                            tint: DrawerDynamicColors.sliderBlurIndigo
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("填充模式")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Picker("填充模式", selection: $bgFillMode) {
                                Text("裁切 Fill").tag(0)
                                Text("适应 Fit").tag(1)
                                Text("拉伸 Stretch").tag(2)
                            }
                            .pickerStyle(.segmented)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("裁切对齐焦点")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Picker("裁切对齐焦点", selection: $bgAlignMode) {
                                Text("居上 Top").tag(0)
                                Text("居中 Center").tag(1)
                                Text("居下 Bottom").tag(2)
                            }
                            .pickerStyle(.segmented)
                        }
                    }

                    // ==================== 3. 手台布局与手感 ====================
                    sectionCard(title: "手台布局与手感", accent: DrawerDynamicColors.sliderRatioBlue) {
                        // Slider 3: 上下区比例 -> 天蓝 / 蔚蓝
                        sliderBlock(
                            title: "上下区比例（天空轨 / 6K）",
                            valueText: "\(Int((settings.skyRatio * 100).rounded()))% / \(100 - Int((settings.skyRatio * 100).rounded()))%",
                            value: $settings.skyRatio,
                            range: 0.20...0.55,
                            step: 0.01,
                            tint: DrawerDynamicColors.sliderRatioBlue
                        )

                        // Slider 4: 防误触死区 -> 玫红 / 洋红
                        sliderBlock(
                            title: "防误触死区",
                            valueText: "\(Int(settings.edgeDeadzonePt.rounded())) pt",
                            value: $settings.edgeDeadzonePt,
                            range: 0...72,
                            step: 2,
                            tint: DrawerDynamicColors.sliderDeadzoneMagenta
                        )

                        // Slider 5: 按键间距（6K 轨距） -> 琥珀橙
                        sliderBlock(
                            title: "按键间距（6K 轨距）",
                            valueText: "\(Int(settings.keyGapPt.rounded())) pt",
                            value: $settings.keyGapPt,
                            range: 0...24,
                            step: 1,
                            tint: DrawerDynamicColors.sliderGapOrange
                        )

                        Toggle(isOn: Binding(
                            get: { settings.hapticEnabled },
                            set: { enabled in
                                settings.hapticEnabled = enabled
                                if enabled { onPreviewHaptic(settings.hapticStrength) }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("按键震动反馈")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                Text("iPhone 支持三档线性震动，iPad 自动静默")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(DrawerDynamicColors.sliderOverlayCyan)

                        if settings.hapticEnabled {
                            Picker("震动强度", selection: Binding(
                                get: { settings.hapticStrength },
                                set: { lvl in
                                    settings.hapticStrength = lvl
                                    onPreviewHaptic(lvl)
                                }
                            )) {
                                ForEach(Self.hapticOptions) { item in
                                    Text(item.label).tag(item.id)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        Toggle(isOn: $settings.slideAcrossKeys) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("滑动跨键触发")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                Text("手指在 6K 区间横滑时平滑切轨触发")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(DrawerDynamicColors.sliderOverlayCyan)

                        Toggle(isOn: $settings.showStatusBar) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("显示顶部状态栏")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                Text("隐藏后仍可单击右上角「⚙ 设置」呼出")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(DrawerDynamicColors.sliderOverlayCyan)

                        Button(role: .destructive, action: onReset) {
                            Label("恢复默认手台布局", systemImage: "arrow.counterclockwise")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DrawerDynamicColors.destructiveText)
                                .frame(maxWidth: .infinity, minHeight: 38)
                        }
                        .buttonStyle(LuminousGlassCapsuleButtonStyle(tintWash: DrawerDynamicColors.destructiveWash))

                        Text("洋红色虚线框外为防误触死区，所有设置均自动持久化保存。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 26)
            }
            // Clip strictly inside the ScrollView viewport (NEVER outside outer `.floatingGlassDrawerSurface`)
            .clipped()
            .padding(.bottom, 4)
        }
        .frame(width: drawerWidth)
        .frame(maxHeight: .infinity)
        .floatingGlassDrawerSurface(cornerRadius: 26)
        .sheet(isPresented: $showLegacyPicker) {
            LegacyPhotoPickerSheet { data in
                if let data = data {
                    bgStore.importImageData(data) { ok in
                        if ok { hasCustomBg = true }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func sectionCard<Content: View>(
        title: String,
        accent: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(accent)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)
            }

            content()
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .luminousScrollingGlassCard(cornerRadius: 20)
    }

    @ViewBuilder
    private func sliderBlock(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(tint)
            }
            Slider(value: value, in: range, step: step)
                .tint(tint)
        }
    }
}

@available(iOS 16.0, *)
private struct ModernPhotoPickerButton: View {
    let onPickedData: (Data) -> Void

    @State private var selectedItem: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $selectedItem, matching: .images, photoLibrary: .shared()) {
            Text("选择照片")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DrawerDynamicColors.sliderOverlayCyan)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(LuminousGlassCapsuleButtonStyle(tintWash: DrawerDynamicColors.primaryCtaWash))
        .onChange(of: selectedItem) { item in
            guard let item = item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await MainActor.run {
                        onPickedData(data)
                        selectedItem = nil
                    }
                }
            }
        }
    }
}
