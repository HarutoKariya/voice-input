import AppKit

@main @MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let coordinator = AppCoordinator()
    private var menu: MenuBarController?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu = MenuBarController(app: coordinator)
        coordinator.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.close()
    }
}
