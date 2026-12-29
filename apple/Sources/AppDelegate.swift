import SwiftUI
import UIKit

/// Root UIHostingController subclass that natively locks fullscreen arcade interaction
/// on iOS / iPadOS (hides status bar, auto-hides home indicator, defers all screen-edge gestures).
final class AntiMistouchHostingController<Content: View>: UIHostingController<Content> {
    override var prefersStatusBarHidden: Bool {
        true
    }

    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation {
        .fade
    }

    override var prefersHomeIndicatorAutoHidden: Bool {
        true
    }

    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
        .all
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .landscape
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        refreshAntiMistouchPreferences()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        refreshAntiMistouchPreferences()
    }

    private func refreshAntiMistouchPreferences() {
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()

        // Eliminate any implicit touch-began delay on root/window gesture recognizers for 0ms arcade tap response
        view.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    private let server = PadTcpServer()
    private let haptics = PadHaptics()
    private let bgStore = BackgroundImageStore()
    private lazy var engine = TouchEngine(
        server: server,
        haptics: haptics,
        settings: PadSettings.load()
    )

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        application.isIdleTimerDisabled = true
        server.start()

        let rootView = ContentView(server: server, engine: engine, bgStore: bgStore)
        let hostingController = AntiMistouchHostingController(rootView: rootView)
        hostingController.view.backgroundColor = .systemBackground

        let win = UIWindow(frame: UIScreen.main.bounds)
        win.rootViewController = hostingController
        win.makeKeyAndVisible()
        self.window = win
        ThemeWindowSync.apply(themeMode: UserDefaults.standard.integer(forKey: "v2_theme_mode"))

        return true
    }

    func applicationWillResignActive(_ application: UIApplication) {
        // Release all held touches if switching apps or locking screen
        engine.clearAllTouches()
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        application.isIdleTimerDisabled = true
        server.refreshLocalIps()
        if !server.isListening {
            server.start()
        }
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        .landscape
    }
}
