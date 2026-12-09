import AppKit
import VoiceInputCore

@MainActor final class AppCoordinator {
    enum State: Equatable {
        case idle, loading(String), recording, transcribing, inserting, error(String)

        var allowsSettings: Bool {
            switch self {
            case .idle, .error: true
            default: false
            }
        }
    }

    private let engine: any TranscriptionEngine
    private let recorder = AudioRecorder()
    private var inserter = TextInserter()
    let hotkey = HotkeyMonitor()
    private(set) var state = State.idle { didSet { changed?() } }
    private(set) var latest: String?
    private var holdTask: Task<Void, Never>?
    private var recordingLimit: Task<Void, Never>?
    private var errorTimer: Task<Void, Never>?
    private var target: TextInserter.Target?
    private var ready = false
    private var generation = 0
    var changed: (() -> Void)?

    init(engine: any TranscriptionEngine = FluidAudioEngine()) {
        self.engine = engine
        hotkey.onAction = { [weak self] action in self?.handle(action) }
        recorder.onDeviceChange = { [weak self] in
            guard let self, self.state == .recording else { return }
            self.cancel()
            self.fail("入力機器が変わったため録音を終了しました。もう一度録音してください。")
        }
    }

    func start() {
        refreshPermissions()
        Task { await load() }
    }

    func refreshPermissions() {
        if PermissionManager.accessibility {
            hotkey.start()
        } else if hotkey.isRunning {
            hotkey.stop()
            cancel()
        }
    }

    func close() {
        hotkey.stop()
        cancel()
        inserter.restore()
    }

    private func load() async {
        let modelGeneration = generation + 1
        generation = modelGeneration
        state = .loading("Nano を読み込み中…")
        do {
            try await engine.prepare(model: .nano) { [weak self] done, total in
                Task { @MainActor in
                    guard let self, self.generation == modelGeneration, case .loading = self.state else { return }
                    self.state = .loading("Nano のモデル取得中（\(done)/\(total)）")
                }
            }
            ready = true
            state = .idle
        } catch {
            fail("モデルを準備できませんでした。通信や空き容量を確認してもう一度試してください。")
        }
    }

    func copyLatest() {
        guard let latest else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(latest, forType: .string)
    }

    private func handle(_ action: HotkeyAction) {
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
        case .cancel:
            cancel()
        }
    }

    private func beginRecording() {
        guard state.allowsSettings else { return }
        do {
            target = TextInserter.Target.current()
            try recorder.start()
            state = .recording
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
        holdTask?.cancel()
        holdTask = nil
        guard state == .recording else { return }
        recordingLimit?.cancel()
        recordingLimit = nil
        _ = recorder.stop()
        target = nil
        state = .idle
    }

    private func finishRecording() {
        recordingLimit?.cancel()
        recordingLimit = nil
        let samples = recorder.stop()
        let destination = target
        target = nil
        guard !RecordingRules.isSilent(samples) else {
            state = .idle
            return
        }
        state = .transcribing
        Task {
            if !ready { await load() }
            guard ready else { return }
            state = .transcribing
            do {
                let text = try await engine.transcribe(samples, style: .clean)
                guard !text.isEmpty else {
                    state = .idle
                    return
                }
                latest = text
                state = .inserting
                if await inserter.insert(text, target: destination, delayMs: 180) {
                    state = .idle
                } else {
                    fail("自動入力できませんでした。メニューから直前の結果をコピーできます。")
                }
            } catch {
                fail("文字起こしに失敗しました。もう一度試してください。")
            }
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
