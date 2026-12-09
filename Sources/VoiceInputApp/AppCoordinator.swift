import AppKit
import OSLog
import VoiceInputCore

@MainActor package final class AppCoordinator {
    package enum State: Equatable {
        case idle, loading(String), recording, transcribing, inserting, error(String)

        var allowsSettings: Bool {
            switch self {
            case .idle, .error: true
            default: false
            }
        }
    }

    private let engine: any TranscriptionEngine
    private let logger = Logger(subsystem: "local.voiceinput", category: "model")
    private let recorder = AudioRecorder()
    private let inputObserver = InputDeviceObserver()
    private let inserter = TextInserter()
    package let settings: SettingsStore
    let history: HistoryStore
    let hotkey = HotkeyMonitor()
    private lazy var hud = RecordingHUDPanel()
    package private(set) var state = State.idle { didSet { changed?() } }
    package private(set) var latest: String?
    private var holdTask: Task<Void, Never>?
    private var recordingLimit: Task<Void, Never>?
    private var errorTimer: Task<Void, Never>?
    private var unloadTimer: Task<Void, Never>?
    private var unloading: Task<Void, Never>?
    private let idleTime: Duration
    private let permissionProbe: (() -> PermissionStatus)?
    private let secureInputProbe: () -> Bool
    private var permissionRetry: Task<Void, Never>?
    package private(set) var permissions = PermissionStatus(accessibility: false, microphone: false, hotkeyRunning: false)
    private var target: TextInserter.Target?
    package private(set) var ready = false
    private var toggleArmed = false
    private var generation = 0
    var changed: (() -> Void)?
    var historyChanged: (() -> Void)?

    package init(engine: any TranscriptionEngine = FluidAudioEngine(),
         settings: SettingsStore = SettingsStore(), idleTime: Duration = .seconds(300),
         permissionProbe: (() -> PermissionStatus)? = nil, history: HistoryStore = HistoryStore(),
         secureInputProbe: (() -> Bool)? = nil) {
        self.engine = engine
        self.settings = settings
        self.history = history
        self.idleTime = idleTime
        self.permissionProbe = permissionProbe
        self.secureInputProbe = secureInputProbe ?? TextInserter.Target.secureInputIsActive
        hotkey.hotkey = settings.hotkey
        hotkey.onAction = { [weak self] action in self?.handle(action) }
        hotkey.consumesEscape = { [weak self] in self?.state == .recording }
        recorder.onDeviceChange = { [weak self] in
            guard let self, self.state == .recording else { return }
            self.cancel()
            self.fail("入力機器が変わったため録音を終了しました。もう一度録音してください。")
        }
    }

    package func start() {
        refreshPermissions()
        if settings.inputDeviceUID != nil { _ = inputDevices() }
        if settings.model == .nano { prepareSelectedModel() }
    }

    func refreshPermissions() {
        let updated = permissionProbe?() ?? systemPermissions()
        if updated != permissions {
            permissions = updated
            if state == .recording && updated.warning != nil {
                cancel()
            } else if updated.microphone && state == .error(PermissionStatus.microphoneWarning) {
                state = .idle
            } else {
                changed?()
            }
        }
        if updated.warning == nil {
            permissionRetry?.cancel()
            permissionRetry = nil
        } else if permissionRetry == nil {
            permissionRetry = Task { [weak self] in
                while self != nil && !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) }
                    catch { return }
                    self?.refreshPermissions()
                }
            }
        }
    }

    private func systemPermissions() -> PermissionStatus {
        let accessible = PermissionManager.accessibility
        if accessible {
            hotkey.start()
        } else {
            hotkey.stop()
        }
        return PermissionStatus(accessibility: accessible, microphone: PermissionManager.microphone,
                                hotkeyRunning: hotkey.isRunning)
    }

    package func close() {
        permissionRetry?.cancel()
        permissionRetry = nil
        hotkey.stop()
        inputObserver.stop()
        cancel()
        unloadTimer?.cancel()
        inserter.restore()
    }

    package func setModel(_ model: VoiceModel) {
        guard state.allowsSettings, settings.model != model || !ready else { return }
        cancel()
        settings.model = model
        ready = false
        prepareSelectedModel()
    }

    func setMode(_ mode: RecordingMode) {
        guard state.allowsSettings else { return }
        cancel()
        settings.mode = mode
        changed?()
    }

    func setHotkey(_ key: Hotkey) {
        guard state.allowsSettings else { return }
        cancel()
        settings.hotkey = key
        hotkey.hotkey = key
        changed?()
    }

    func inputDevices() -> [InputDevice] {
        guard let devices = InputDevice.available() else {
            watchSelectedInput()
            return []
        }
        _ = resolveSelectedInput(in: devices)
        watchSelectedInput()
        return devices
    }

    package func resolveSelectedInput(in devices: [InputDevice]) -> InputDevice? {
        guard let uid = settings.inputDeviceUID else { return nil }
        if let selected = devices.first(where: { $0.uid == uid }) { return selected }
        settings.inputDeviceUID = nil
        inputObserver.stop()
        if state == .recording {
            cancel()
            fail("選んだマイクが外れたため録音を終了しました。次回はシステムの入力を使います。")
        }
        return nil
    }

    func setInputDevice(_ uid: String?) {
        guard state.allowsSettings else { return }
        cancel()
        settings.inputDeviceUID = uid
        if uid == nil { inputObserver.stop() }
        else { _ = inputDevices() }
    }

    private func watchSelectedInput() {
        guard settings.inputDeviceUID != nil else { return }
        inputObserver.start { [weak self] in
            guard let devices = InputDevice.available() else { return }
            _ = self?.resolveSelectedInput(in: devices)
        }
    }

    func pruneHistory() {
        do {
            _ = try history.entries(retention: settings.historyRetention)
        } catch {
            logger.warning("Unable to read or prune transcription history")
        }
    }

    func clearHistory() throws {
        try history.clear()
        latest = nil
    }

    package func deleteHistory(id: UUID) throws {
        if let removed = try history.delete(id: id), removed.text == latest {
            latest = nil
        }
    }

    package func prepareSelectedModel() {
        guard state.allowsSettings, !ready else { return }
        state = .loading("\(settings.model.title) を読み込み中…")
        Task {
            if await load() {
                state = .idle
                scheduleUnload()
            }
        }
    }

    private func load() async -> Bool {
        unloadTimer?.cancel()
        unloadTimer = nil
        if let unloading { await unloading.value }
        let model = settings.model
        let modelGeneration = generation + 1
        generation = modelGeneration
        do {
            try await engine.prepare(model: model) { [weak self] done, total in
                Task { @MainActor in
                    guard let self, self.generation == modelGeneration, case .loading = self.state else { return }
                    self.state = .loading("\(model.title) のモデル取得中（\(done)/\(total)）")
                }
            }
            ready = true
            logger.notice("Model ready: \(model.rawValue, privacy: .public)")
            return true
        } catch {
            fail("モデルを準備できませんでした。通信や空き容量を確認してもう一度試してください。")
            return false
        }
    }

    private func scheduleUnload() {
        unloadTimer?.cancel()
        guard settings.model == .large, ready else { return }
        let idleTime = self.idleTime
        unloadTimer = Task { [weak self] in
            do { try await Task.sleep(for: idleTime) }
            catch { return }
            guard let self, self.state.allowsSettings else { return }
            self.ready = false
            let engine = self.engine
            self.unloading = Task { await engine.unload() }
            self.changed?()
        }
    }

    func copyLatest() {
        guard let latest else { return }
        copy(latest)
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func reportLoginError() {
        guard state.allowsSettings else { return }
        fail("ログイン項目を変更できませんでした。システム設定で確認してください。")
    }

    func reportDictionaryError() {
        guard state.allowsSettings else { return }
        fail("ユーザー辞書を開けませんでした。")
    }

    package func handle(_ action: HotkeyAction) {
        if action == .cancel && permissions.hotkeyRunning && !hotkey.isRunning && permissionProbe == nil {
            refreshPermissions()
        }
        if settings.mode == .toggle {
            switch action {
            case .press:
                toggleArmed = state.allowsSettings || state == .recording
            case .release:
                guard toggleArmed else { return }
                toggleArmed = false
                if state == .recording { finishRecording() }
                else { beginRecording() }
            case .chord:
                toggleArmed = false
            case .cancel:
                cancel()
            }
            return
        }
        switch action {
        case .press:
            guard state.allowsSettings else { return }
            holdTask?.cancel()
            holdTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(Int(RecordingRules.minimumHoldSeconds * 1000))) }
                catch { return }
                self?.holdTask = nil
                self?.beginRecording()
            }
        case .release:
            let wasPending = holdTask != nil
            holdTask?.cancel()
            holdTask = nil
            if state == .recording {
                finishRecording()
            } else if wasPending && state.allowsSettings && !permissions.microphone {
                fail(PermissionStatus.microphoneWarning)
            }
        case .chord, .cancel:
            cancel()
        }
    }

    private func beginRecording() {
        guard state.allowsSettings else { return }
        refreshPermissions()
        guard permissions.microphone else {
            fail(PermissionStatus.microphoneWarning)
            return
        }
        guard permissions.warning == nil else { return }
        do {
            let input: InputDevice?
            if settings.inputDeviceUID != nil {
                guard let devices = InputDevice.available() else { throw CocoaError(.featureUnsupported) }
                input = resolveSelectedInput(in: devices)
            } else {
                input = nil
            }
            target = TextInserter.Target.current()
            guard !secureInputProbe() else {
                target = nil
                fail("保護された入力欄では録音できません。")
                return
            }
            try recorder.start(device: input)
            unloadTimer?.cancel()
            unloadTimer = nil
            state = .recording
            hud.recording { [weak self] in self?.recorder.level ?? 0 }
            recordingLimit = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(RecordingRules.maximumSeconds)) }
                catch { return }
                if self?.state == .recording { self?.finishRecording() }
            }
        } catch {
            fail("マイクから録音を始められませんでした。入力機器を確認してください。")
        }
    }

    private func cancel() {
        toggleArmed = false
        holdTask?.cancel()
        holdTask = nil
        guard state == .recording else { return }
        recordingLimit?.cancel()
        recordingLimit = nil
        _ = recorder.stop()
        hud.hide()
        target = nil
        state = .idle
        scheduleUnload()
    }

    private func finishRecording() {
        recordingLimit?.cancel()
        recordingLimit = nil
        let samples = recorder.stop()
        let destination = target
        target = nil
        if secureInputProbe() {
            hud.hide()
            fail("保護された入力が有効になったため録音を破棄しました。")
            scheduleUnload()
            return
        }
        guard !RecordingRules.isSilent(samples) else {
            hud.hide()
            state = .idle
            scheduleUnload()
            return
        }
        state = ready ? .transcribing : .loading("\(settings.model.title) を読み込み中…")
        hud.transcribing()
        let style = settings.style
        Task {
            if !ready {
                guard await load() else {
                    hud.hide()
                    return
                }
            }
            state = .transcribing
            do {
                let rawText = try await engine.transcribe(samples, style: style)
                hud.hide()
                guard !rawText.isEmpty else {
                    state = .idle
                    scheduleUnload()
                    return
                }
                let text = UserDictionary.applySavedRules(to: rawText)
                guard let saved = retainResult(text, appName: destination?.appName) else {
                    fail("保護された入力が有効になったため文字起こし結果を破棄しました。")
                    scheduleUnload()
                    return
                }
                state = .inserting
                if await inserter.insert(text, target: destination, delayMs: settings.pasteDelayMs) {
                    if saved { state = .idle }
                    else { fail("文字は入力されましたが、履歴を保存できませんでした。") }
                } else {
                    fail("自動入力できませんでした。メニューから直前の結果をコピーできます。")
                }
            } catch {
                hud.hide()
                fail("文字起こしに失敗しました。もう一度試してください。")
            }
            scheduleUnload()
        }
    }

    // Nil means protected input: no clipboard insertion, history, or recent-result copy.
    package func retainResult(_ text: String, appName: String?) -> Bool? {
        guard !secureInputProbe() else { return nil }
        latest = text
        return saveHistory(text, appName: appName)
    }

    private func saveHistory(_ text: String, appName: String?) -> Bool {
        guard settings.savesHistory else { return true }
        do {
            try history.record(text, appName: appName, enabled: true, retention: settings.historyRetention)
            historyChanged?()
            return true
        } catch {
            logger.error("Unable to write transcription history")
            return false
        }
    }

    private func fail(_ message: String) {
        state = .error(message)
        errorTimer?.cancel()
        errorTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) }
            catch { return }
            if case .error = self?.state { self?.state = .idle }
        }
    }
}
