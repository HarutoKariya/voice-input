import AppKit

@MainActor final class MenuBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let app: AppCoordinator
    private let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    init(app: AppCoordinator) {
        self.app = app
        super.init()
        menu.delegate = self
        item.menu = menu
        app.changed = { [weak self] in self?.render() }
        render()
    }

    func render() {
        let icon: String
        let title: String
        switch app.state {
        case .idle:
            icon = "mic"
            title = "右 Command を押したまま話す"
        case .loading(let message):
            icon = "arrow.down.circle"
            title = message
        case .recording:
            icon = "mic.fill"
            title = "録音中"
        case .transcribing:
            icon = "waveform"
            title = "文字起こし中…"
        case .inserting:
            icon = "text.insert"
            title = "入力中…"
        case .error(let message):
            icon = "exclamationmark.triangle"
            title = message
        }
        status.title = title
        item.button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: title)
        item.button?.contentTintColor = app.state == .recording ? .systemRed : nil
        item.button?.toolTip = title
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        app.refreshPermissions()
        menu.removeAllItems()
        menu.addItem(status)
        if !PermissionManager.microphone {
            add("マイクを許可…", action: #selector(mic))
        }
        if !PermissionManager.accessibility {
            add("アクセシビリティを許可…", action: #selector(accessibility))
        } else if !app.hotkey.isRunning {
            add("入力監視の設定を開く…", action: #selector(inputMonitoring))
        }
        menu.addItem(.separator())
        if app.latest != nil { add("直前の文字起こしをコピー", action: #selector(copyLatest)) }
        add("VoiceInput を終了", action: #selector(quit))
    }

    private func add(_ title: String, action: Selector) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
    }

    @objc private func mic() { Task { await PermissionManager.requestMicrophone() } }
    @objc private func accessibility() { PermissionManager.requestAccessibility() }
    @objc private func inputMonitoring() { PermissionManager.openSettings("Privacy_ListenEvent") }
    @objc private func copyLatest() { app.copyLatest() }
    @objc private func quit() { NSApp.terminate(nil) }
}
