import UIKit

final class PadHaptics {
    private let lightGen = UIImpactFeedbackGenerator(style: .light)
    private let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private let heavyGen = UIImpactFeedbackGenerator(style: .heavy)

    init() {
        lightGen.prepare()
        mediumGen.prepare()
        heavyGen.prepare()
    }

    func triggerKey(strength: Int) {
        switch strength {
        case 1:
            lightGen.impactOccurred()
            lightGen.prepare()
        case 3:
            heavyGen.impactOccurred()
            heavyGen.prepare()
        default:
            mediumGen.impactOccurred()
            mediumGen.prepare()
        }
    }
}
