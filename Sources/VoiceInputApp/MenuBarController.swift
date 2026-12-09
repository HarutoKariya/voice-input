import AppKit
import ServiceManagement
import VoiceInputCore

@MainActor final class MenuBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let app: AppCoordinator
    private let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    init(app: AppCoordinator) {
        self.app = app
        super.init()
        menu.autoenablesItems = false
        status.isEnabled = false
        menu.delegate = self
        item.menu = menu
        app.changed = { [weak self] in self?.render() }
        render()
    }

    func render() {
        var icon: String
        var title: String
        switch app.state {
        case .idle:
            icon = "mic"
            let key = app.settings.hotkey.title
            title = app.settings.mode == .hold ? "\(key) を長押しして話す" : "\(key) を押して離すと録音開始"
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
        if let warning = app.permissions.warning {
            icon = "exclamationmark.triangle"
            if case .loading = app.state {
                title = "\(warning) \(title)"
            } else {
                title = warning
            }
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
        if !app.permissions.microphone {
            add("マイクを許可…", action: #selector(mic))
        }
        if !app.permissions.accessibility {
            add("アクセシビリティを許可…", action: #selector(accessibility))
        } else if !app.permissions.hotkeyRunning {
            add("入力監視の設定を開く…", action: #selector(inputMonitoring))
        }
        menu.addItem(.separator())
        let settings = app.settings
        let editable = app.state.allowsSettings
        choices("録音方法", entries: RecordingMode.allCases.map { ($0.title, $0.rawValue) },
                selection: settings.mode.rawValue, action: #selector(setMode(_:)), enabled: editable)
        choices("録音キー", entries: Hotkey.allCases.map { ($0.title, $0.rawValue) },
                selection: settings.hotkey.rawValue, action: #selector(setHotkey(_:)), enabled: editable)
        choices("文字起こしモデル", entries: VoiceModel.allCases.map { ($0.title, $0.rawValue) },
                selection: settings.model.rawValue, action: #selector(setModel(_:)), enabled: editable)
        let fillers = add("フィラーを除去", action: #selector(toggleFillers), enabled: editable)
        fillers.state = settings.style == .clean ? .on : .off
        choices("貼り付け後の待ち時間", entries: [180, 250, 350, 500].map { ("\($0) ms", String($0)) },
                selection: String(settings.pasteDelayMs), action: #selector(setDelay(_:)), enabled: editable)
        if !app.ready && editable && settings.model == .nano {
            add("モデルを読み込む", action: #selector(retryModel))
        }
        let loginStatus = SMAppService.mainApp.status
        let login = add("ログイン時に起動", action: #selector(toggleLogin))
        login.state = loginStatus == .enabled ? .on : loginStatus == .requiresApproval ? .mixed : .off
        if loginStatus == .requiresApproval {
            add("ログイン項目の設定を開く…", action: #selector(openLoginSettings))
        }
        menu.addItem(.separator())
        if app.latest != nil { add("直前の文字起こしをコピー", action: #selector(copyLatest)) }
        add("VoiceInput を終了", action: #selector(quit))
    }

    @discardableResult
    private func add(_ title: String, action: Selector, enabled: Bool = true) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        return item
    }

    private func choices(_ title: String, entries: [(String, String)], selection: String,
                         action: Selector, enabled: Bool) {
        let parent = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let children = NSMenu()
        children.autoenablesItems = false
        parent.submenu = children
        for (name, value) in entries {
            let item = children.addItem(withTitle: name, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = value == selection ? .on : .off
            item.isEnabled = enabled
        }
    }

    @objc private func mic() {
        Task {
            await PermissionManager.requestMicrophone()
            app.refreshPermissions()
        }
    }
    @objc private func accessibility() { PermissionManager.requestAccessibility() }
    @objc private func inputMonitoring() { PermissionManager.openSettings("Privacy_ListenEvent") }
    @objc private func copyLatest() { app.copyLatest() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func retryModel() { app.prepareSelectedModel() }
    @objc private func setMode(_ item: NSMenuItem) {
        if let value = item.representedObject as? String, let mode = RecordingMode(rawValue: value) { app.setMode(mode) }
    }
    @objc private func setHotkey(_ item: NSMenuItem) {
        if let value = item.representedObject as? String, let key = Hotkey(rawValue: value) { app.setHotkey(key) }
    }
    @objc private func setModel(_ item: NSMenuItem) {
        if let value = item.representedObject as? String, let model = VoiceModel(rawValue: value) { app.setModel(model) }
    }
    @objc private func toggleFillers() {
        guard app.state.allowsSettings else { return }
        app.settings.style = app.settings.style == .clean ? .verbatim : .clean
    }
    @objc private func setDelay(_ item: NSMenuItem) {
        guard app.state.allowsSettings else { return }
        if let value = item.representedObject as? String, let delay = Int(value) { app.settings.pasteDelayMs = delay }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            } else {
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            app.reportLoginError()
        }
    }

    @objc private func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
}
