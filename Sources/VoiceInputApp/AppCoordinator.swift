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
    private let inserter = TextInserter()
    package let settings: SettingsStore
    let hotkey = HotkeyMonitor()
    private lazy var hud = RecordingHUDPanel()
    package private(set) var state = State.idle { didSet { changed?() } }
    private(set) var latest: String?
    private var holdTask: Task<Void, Never>?
    private var recordingLimit: Task<Void, Never>?
    private var errorTimer: Task<Void, Never>?
    private var unloadTimer: Task<Void, Never>?
    private var unloading: Task<Void, Never>?
    private let idleTime: Duration
    private var target: TextInserter.Target?
    package private(set) var ready = false
    private var toggleArmed = false
    private var generation = 0
    var changed: (() -> Void)?

    package init(engine: any TranscriptionEngine = FluidAudioEngine(),
         settings: SettingsStore = SettingsStore(), idleTime: Duration = .seconds(300)) {
        self.engine = engine
        self.settings = settings
        self.idleTime = idleTime
        hotkey.hotkey = settings.hotkey
        hotkey.onAction = { [weak self] action in self?.handle(action) }
        recorder.onDeviceChange = { [weak self] in
            guard let self, self.state == .recording else { return }
            self.cancel()
            self.fail("入力機器が変わったため録音を終了しました。もう一度録音してください。")
        }
    }

    func start() {
        refreshPermissions()
        if settings.model == .nano { prepareSelectedModel() }
    }

    func refreshPermissions() {
        if PermissionManager.accessibility {
            hotkey.start()
        } else if hotkey.isRunning {
            hotkey.stop()
            cancel()
        }
    }

    package func close() {
        hotkey.stop()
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
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(latest, forType: .string)
    }

    func reportLoginError() {
        guard state.allowsSettings else { return }
        fail("ログイン項目を変更できませんでした。システム設定で確認してください。")
    }

    func handle(_ action: HotkeyAction) {
        if settings.mode == .toggle {
            switch action {
            case .press:
                toggleArmed = state.allowsSettings || state == .recording
            case .release:
                guard toggleArmed else { return }
                toggleArmed = false
                if state == .recording { finishRecording() }
                else if PermissionManager.microphone { beginRecording() }
            case .chord:
                toggleArmed = false
            case .cancel:
                cancel()
            }
            return
        }
        switch action {
        case .press:
            guard state.allowsSettings, PermissionManager.microphone else { return }
            holdTask?.cancel()
            holdTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(Int(RecordingRules.minimumHoldSeconds * 1000))) }
                catch { return }
                self?.beginRecording()
            }
        case .release:
            holdTask?.cancel()
            holdTask = nil
            if state == .recording { finishRecording() }
        case .chord, .cancel:
            cancel()
        }
    }

    private func beginRecording() {
        guard state.allowsSettings else { return }
        do {
            target = TextInserter.Target.current()
            try recorder.start()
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
                let text = try await engine.transcribe(samples, style: style)
                hud.hide()
                guard !text.isEmpty else {
                    state = .idle
                    scheduleUnload()
                    return
                }
                latest = text
                state = .inserting
                if await inserter.insert(text, target: destination, delayMs: settings.pasteDelayMs) {
                    state = .idle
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
