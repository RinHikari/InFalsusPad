import Foundation

struct PadSettings: Equatable {
    var skyRatio: Double = 0.35
    var edgeDeadzonePt: Double = 16.0
    var keyGapPt: Double = 8.0
    var slideAcrossKeys: Bool = true
    var showStatusBar: Bool = true
    var hapticEnabled: Bool = true
    var hapticStrength: Int = 2 // 1 = 轻柔, 2 = 适中, 3 = 强劲

    static let defaults = PadSettings()

    private static let kSkyRatio = "v2_sky_ratio"
    private static let kDeadzone = "v2_edge_deadzone"
    private static let kKeyGap = "v2_key_gap"
    private static let kSlideAcross = "v2_slide_across"
    private static let kShowStatusBar = "v2_show_status_bar"
    private static let kHapticEnabled = "v2_haptic_enabled"
    private static let kHapticStrength = "v2_haptic_strength"

    mutating func sanitize() {
        skyRatio = min(max(skyRatio, 0.20), 0.55)
        edgeDeadzonePt = min(max(edgeDeadzonePt, 0.0), 72.0)
        keyGapPt = min(max(keyGapPt, 0.0), 24.0)
        hapticStrength = min(max(hapticStrength, 1), 3)
    }

    static func load() -> PadSettings {
        let ud = UserDefaults.standard
        var s = PadSettings.defaults
        if ud.object(forKey: kSkyRatio) != nil { s.skyRatio = ud.double(forKey: kSkyRatio) }
        if ud.object(forKey: kDeadzone) != nil { s.edgeDeadzonePt = ud.double(forKey: kDeadzone) }
        if ud.object(forKey: kKeyGap) != nil { s.keyGapPt = ud.double(forKey: kKeyGap) }
        if ud.object(forKey: kSlideAcross) != nil { s.slideAcrossKeys = ud.bool(forKey: kSlideAcross) }
        if ud.object(forKey: kShowStatusBar) != nil { s.showStatusBar = ud.bool(forKey: kShowStatusBar) }
        if ud.object(forKey: kHapticEnabled) != nil { s.hapticEnabled = ud.bool(forKey: kHapticEnabled) }
        if ud.object(forKey: kHapticStrength) != nil { s.hapticStrength = ud.integer(forKey: kHapticStrength) }
        s.sanitize()
        return s
    }

    func save() {
        var clean = self
        clean.sanitize()
        let ud = UserDefaults.standard
        ud.set(clean.skyRatio, forKey: Self.kSkyRatio)
        ud.set(clean.edgeDeadzonePt, forKey: Self.kDeadzone)
        ud.set(clean.keyGapPt, forKey: Self.kKeyGap)
        ud.set(clean.slideAcrossKeys, forKey: Self.kSlideAcross)
        ud.set(clean.showStatusBar, forKey: Self.kShowStatusBar)
        ud.set(clean.hapticEnabled, forKey: Self.kHapticEnabled)
        ud.set(clean.hapticStrength, forKey: Self.kHapticStrength)
    }
}
