import Carbon
import Foundation
import IOKit.hidsystem
import VoiceInputCore
import VoiceInputAppSupport

func check(_ condition: Bool, file: StaticString = #file, line: UInt = #line) {
    guard condition else { fatalError("Check failed", file: file, line: line) }
}

func require<T>(_ optional: T?, file: StaticString = #file, line: UInt = #line) -> T {
    guard let value = optional else { fatalError("Missing value", file: file, line: line) }
    return value
}

@main struct VoiceInputChecks {
    @MainActor static func main() async throws {
        silenceGateRejectsEmptyAndQuietRecordings()
        preferencesPersistAcrossStoreInstances()
        await rightCommandAllowsTheNormalPasteShortcut()
        try await modelLoadingIsExclusiveAndLargeModelUnloadsAndReloads()
        print("4 checks passed")
    }
}

func silenceGateRejectsEmptyAndQuietRecordings() {
    check(RecordingRules.isSilent([]))
    check(RecordingRules.isSilent(Array(repeating: 0, count: 16_000)))
    check(RecordingRules.isSilent(Array(repeating: 0.0001, count: 16_000)))
    check(!RecordingRules.isSilent(Array(repeating: 0.01, count: 16_000)))
}

@MainActor func preferencesPersistAcrossStoreInstances() {
    let suite = "VoiceInputTests.\(UUID().uuidString)"
    let defaults = require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = SettingsStore(defaults: defaults)
    check(settings.hotkey == .rightCommand)
    check(settings.mode == .hold)
    check(settings.model == .nano)
    check(settings.style == .clean)
    check(settings.pasteDelayMs == 180)
    settings.hotkey = .optionSpace
    settings.mode = .toggle
    settings.model = .large
    settings.style = .verbatim
    settings.pasteDelayMs = 250
    let reopened = SettingsStore(defaults: defaults)
    check(reopened.hotkey == .optionSpace)
    check(reopened.mode == .toggle)
    check(reopened.model == .large)
    check(reopened.style == .verbatim)
    check(reopened.pasteDelayMs == 250)
}

@MainActor func rightCommandAllowsTheNormalPasteShortcut() async {
    let monitor = HotkeyMonitor()
    var actions: [HotkeyAction] = []
    monitor.onAction = { actions.append($0) }
    let commandDown = require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_RightCommand), keyDown: true))
    commandDown.flags = [.maskCommand, CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK))]
    let commandUp = require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_RightCommand), keyDown: false))
    commandUp.flags = []
    let paste = require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true))
    paste.flags = .maskCommand
    let pasteUp = require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false))
    check(!monitor.handle(.flagsChanged, commandDown))
    check(!monitor.handle(.keyDown, paste))
    check(!monitor.handle(.keyUp, pasteUp))
    check(!monitor.handle(.flagsChanged, commandUp))
    check(!monitor.handle(.flagsChanged, commandDown))
    check(!monitor.handle(.flagsChanged, commandUp))
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        DispatchQueue.main.async { continuation.resume() }
    }
    check(actions == [.press, .chord, .press, .release])
}

private actor TestEngine: TranscriptionEngine {
    private(set) var loaded: [VoiceModel] = []
    private(set) var unloadCount = 0

    func prepare(model: VoiceModel, progress: (@Sendable (Int, Int) -> Void)?) async throws {
        loaded.append(model)
        try await Task.sleep(for: .milliseconds(30))
    }

    func transcribe(_ audio: [Float], style: TranscriptStyle) async throws -> String { "" }
    func unload() async { unloadCount += 1 }
}

@MainActor func modelLoadingIsExclusiveAndLargeModelUnloadsAndReloads() async throws {
    let suite = "VoiceInputTests.\(UUID().uuidString)"
    let defaults = require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let engine = TestEngine()
    let app = AppCoordinator(engine: engine, settings: SettingsStore(defaults: defaults), idleTime: .milliseconds(60))
    app.setModel(.large)
    app.setModel(.nano)
    app.prepareSelectedModel()
    check(app.settings.model == .large)
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(2)
    while await engine.unloadCount == 0 && clock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    check(await engine.loaded == [.large])
    check(await engine.unloadCount == 1)
    check(!app.ready)
    app.prepareSelectedModel()
    while await engine.loaded.count < 2 && clock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    check(await engine.loaded == [.large, .large])
    while app.state != .idle && clock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    app.close()
}
