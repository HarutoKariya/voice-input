import AppKit
import VoiceInputCore

@MainActor public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let coordinator = AppCoordinator()
    private var menu: MenuBarController?

    public static func run() {
        FluidAudioEngine.suppressVerboseLogs()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        menu = MenuBarController(app: coordinator)
        coordinator.start()
        coordinator.pruneHistory()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        coordinator.close()
    }
}
