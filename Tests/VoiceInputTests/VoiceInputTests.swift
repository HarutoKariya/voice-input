import AppKit
import AVFoundation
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
        await rightCommandAllowsMouseShortcuts()
        await droppedKeyUpDoesNotDisableRecordingKey()
        await optionSpaceEndsWhenOptionIsReleasedAndEscapeCanBeConsumed()
        await clipboardSkipsUnavailableTypesAndRestoresReadableData()
        await oversizedClipboardStillAllowsPaste()
        await pasteChecksTargetOnceAndPreservesNewCopies()
        try await permissionsRecoverWithoutOpeningTheMenu()
        try await modelLoadingIsExclusiveAndLargeModelUnloadsAndReloads()
        dictionaryUsesLongestLiteralMatchWithoutCascading()
        dictionaryRespectsASCIIWordBoundaries()
        try historyPersistsSearchesAndDeletes()
        try historyKeepsItsRetentionAndDisabledSetting()
        microphoneSelectionSurvivesIDChangeAndFallsBackOnRemoval()
        dictionaryMatchesBothUnicodeRepresentations()
        try secureInputBlocksRecordingAndResultRetention()
        try historyUsesOwnerOnlyFilePermissions()
        try deletingLatestHistoryClearsOnlyTheMatchingResult()
        recordingConvertsAfterTheInputFormatChanges()
        await audioTapAcceptsPCMFromBackgroundQueue()
        try dictionaryMigratesLegacySpacesAndTabs()
        try dictionaryUsesSavedEditsAndDoesNotRestoreDeletedRows()
        print("24 checks passed")
        if CommandLine.arguments.dropFirst().contains("--microphone") {
            try await microphoneReceivesRealAudioBuffers()
        }
    }
}

@MainActor func audioTapAcceptsPCMFromBackgroundQueue() async {
    let buffer = require(RecordingBuffer())
    let tap = buffer.tapBlock
    await withCheckedContinuation { (completion: CheckedContinuation<Void, Never>) in
        DispatchQueue.global(qos: .userInitiated).async {
            check(!Thread.isMainThread)
            let format = require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
            let pcm = require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
            pcm.frameLength = pcm.frameCapacity
            let samples = require(pcm.floatChannelData)[0]
            for index in 0..<Int(pcm.frameLength) { samples[index] = 0.25 }
            tap(pcm, AVAudioTime(sampleTime: 0, atRate: format.sampleRate))
            completion.resume()
        }
    }
    check(buffer.take().contains { $0 > 0.1 })
}

@MainActor func microphoneReceivesRealAudioBuffers() async throws {
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
        throw CocoaError(.fileReadNoPermission)
    }
    let recorder = AudioRecorder()
    try recorder.start(device: nil)
    defer { _ = recorder.stop() }
    try await Task.sleep(for: .seconds(1))
    let frames = recorder.stop().count
    check(frames > 0)
    print("Real microphone: received \(frames) frames in memory")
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
    check(settings.savesHistory)
    check(settings.historyRetention == .month)
    check(settings.inputDeviceUID == nil)
    settings.hotkey = .optionSpace
    settings.mode = .toggle
    settings.model = .large
    settings.style = .verbatim
    settings.pasteDelayMs = 250
    settings.savesHistory = false
    settings.historyRetention = .week
    settings.inputDeviceUID = "demo-input"
    let reopened = SettingsStore(defaults: defaults)
    check(reopened.hotkey == .optionSpace)
    check(reopened.mode == .toggle)
    check(reopened.model == .large)
    check(reopened.style == .verbatim)
    check(reopened.pasteDelayMs == 250)
    check(!reopened.savesHistory)
    check(reopened.historyRetention == .week)
    check(reopened.inputDeviceUID == "demo-input")
}

func dictionaryUsesLongestLiteralMatchWithoutCascading() {
    let dictionary = UserDictionary("\u{FEFF}# コメント\r\n東京\t東京駅\r\n東京大学\t東大\n東大\t大学\n東京\t無視\n不正な行")
    check(dictionary.apply(to: "東京大学と東京と東大") == "東大と東京駅と大学")
    check(dictionary.apply(to: "変更なし") == "変更なし")
}

func dictionaryRespectsASCIIWordBoundaries() {
    let dictionary = UserDictionary("mac\tMac\nmacOS\tmacOS正式")
    check(dictionary.apply(to: "macとmacOS、macOS27、imac、mac_book、(mac)。")
          == "MacとmacOS正式、macOS27、imac、mac_book、(Mac)。")
    check(dictionary.apply(to: "mac mac") == "Mac Mac")
}

func dictionaryMatchesBothUnicodeRepresentations() {
    let dictionary = UserDictionary("か\u{3099}く\tガ\u{0301}ク\nぱく\tパーク")
    let result = dictionary.apply(to: "がく・は\u{309A}く")
    check(result == "ガ\u{0301}ク・パーク")
    let composedOutput = UserDictionary("語\tか\u{3099}く").apply(to: "語")
    check(Array(composedOutput.unicodeScalars.map(\.value)) == [0x304C, 0x304F])
}

@MainActor func dictionaryMigratesLegacySpacesAndTabs() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let legacy = directory.appending(path: "dictionary.txt")
    let original = "# テスト用の登録\nゆうざあ　ユーザー\nこあおーでぃお\tCore Audio\n音声入力  音声認識\n"
    try Data(original.utf8).write(to: legacy)

    let entries = try DictionaryStore(directory: directory).load()
    check(entries.count == 3)
    check(UserDictionary(entries: entries).apply(to: "ゆうざあとこあおーでぃおの音声入力")
          == "ユーザーとCore Audioの音声認識")
    check(try String(contentsOf: legacy, encoding: .utf8) == original)
    check(FileManager.default.fileExists(atPath: directory.appending(path: "dictionary.json").path))
    check(try DictionaryStore(directory: directory).load() == entries)
}

@MainActor func dictionaryUsesSavedEditsAndDoesNotRestoreDeletedRows() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = DictionaryStore(directory: directory)
    let first = DictionaryEntry(source: "にほんご", replacement: "日本語")
    try store.save([first])
    try Data("にほんご　旧表記\n".utf8).write(to: directory.appending(path: "dictionary.txt"))
    let second = DictionaryEntry(source: "にほんご", replacement: "日本語入力")
    try store.save([second])
    check(try UserDictionary(entries: store.load()).apply(to: "にほんごを使う") == "日本語入力を使う")

    do {
        try store.save([second, first])
        fatalError("Duplicate dictionary entries should be rejected")
    } catch {
        check(try store.load() == [second])
    }
    try store.save([])
    check(try DictionaryStore(directory: directory).load().isEmpty)
}

@MainActor func secureInputBlocksRecordingAndResultRetention() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let suite = "VoiceInputTests.\(UUID().uuidString)"
    let defaults = require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let history = HistoryStore(file: directory.appending(path: "history.json"))
    let settings = SettingsStore(defaults: defaults)
    settings.mode = .toggle
    var protected = true
    let app = AppCoordinator(engine: TestEngine(), settings: settings,
                             permissionProbe: { PermissionStatus(accessibility: true, microphone: true, hotkeyRunning: true) },
                             history: history, secureInputProbe: { protected })
    app.handle(.press)
    app.handle(.release)
    check(app.state == .error("保護された入力欄では録音できません。"))
    check(app.latest == nil)
    check(try history.entries(retention: .month).isEmpty)
    protected = false
    check(app.retainResult("通常の結果", appName: "メモ") == true)
    protected = true
    check(app.retainResult("保護された結果", appName: "テスト") == nil)
    check(app.latest == "通常の結果")
    check(try history.entries(retention: .month).map(\.text) == ["通常の結果"])
    app.close()
}

@MainActor func historyUsesOwnerOnlyFilePermissions() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "history.json")
    let history = HistoryStore(file: file)
    let manager = FileManager.default
    try history.record("一件目", appName: nil, enabled: true, retention: .month)
    check(try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)

    try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
    check(try history.entries(retention: .month).map(\.text) == ["一件目"])
    check(try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)

    try history.record("二件目", appName: nil, enabled: true, retention: .month)
    check(try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
}

@MainActor func deletingLatestHistoryClearsOnlyTheMatchingResult() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let suite = "VoiceInputTests.\(UUID().uuidString)"
    let defaults = require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let history = HistoryStore(file: directory.appending(path: "history.json"))
    let app = AppCoordinator(engine: TestEngine(), settings: SettingsStore(defaults: defaults),
                             history: history, secureInputProbe: { false })
    check(app.retainResult("前回", appName: nil) == true)
    check(app.retainResult("直前", appName: nil) == true)
    let entries = try history.entries(retention: .month)
    try app.deleteHistory(id: entries[1].id)
    check(app.latest == "直前")
    try app.deleteHistory(id: entries[0].id)
    check(app.latest == nil)
    check(try history.entries(retention: .month).isEmpty)
}

func recordingConvertsAfterTheInputFormatChanges() {
    let recorder = require(RecordingBuffer())
    let stereo = require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000,
                                       channels: 2, interleaved: false))
    let floatFrames = require(AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: 4_800))
    floatFrames.frameLength = floatFrames.frameCapacity
    let floatChannels = require(floatFrames.floatChannelData)
    for channel in 0..<Int(stereo.channelCount) {
        for index in 0..<Int(floatFrames.frameLength) { floatChannels[channel][index] = 0.25 }
    }
    let mono = require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                     channels: 1, interleaved: false))
    let intFrames = require(AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 1_600))
    intFrames.frameLength = intFrames.frameCapacity
    let intSamples = require(intFrames.int16ChannelData)[0]
    for index in 0..<Int(intFrames.frameLength) { intSamples[index] = -8_192 }
    recorder.append(floatFrames)
    recorder.append(intFrames)
    let samples = recorder.take()
    check(samples.count > 2_800)
    check(samples.prefix(1_400).contains { $0 > 0.1 })
    check(samples.suffix(1_400).contains { $0 < -0.1 })
}

@MainActor func historyPersistsSearchesAndDeletes() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "history.json")
    let history = HistoryStore(file: file)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try history.record("研究メモ\n二行目", appName: "TextEdit", enabled: true, retention: .month, now: now)
    try history.record("貼り付け先なし", appName: nil, enabled: true, retention: .month, now: now)
    let reopened = HistoryStore(file: file)
    let entries = try reopened.entries(retention: .month, now: now)
    check(entries.map(\.text) == ["貼り付け先なし", "研究メモ\n二行目"])
    check(entries[1].date == now && entries[1].appName == "TextEdit")
    check(HistoryStore.search("二行", in: entries) == [entries[1]])
    check(HistoryStore.search("textedit", in: entries) == [entries[1]])
    try reopened.delete(id: entries[1].id)
    check(try reopened.entries(retention: .month, now: now) == [entries[0]])
    try reopened.clear()
    try reopened.clear()
    check(try reopened.entries(retention: .month, now: now).isEmpty)
    check(!FileManager.default.fileExists(atPath: file.path))
}

@MainActor func historyKeepsItsRetentionAndDisabledSetting() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "history.json")
    let history = HistoryStore(file: file)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400
    try history.record("保存しない", appName: nil, enabled: false, retention: .week, now: now)
    check(!FileManager.default.fileExists(atPath: file.path))
    for (days, text) in [(31, "古い"), (8, "中間"), (7, "境界")] {
        try history.record(text, appName: nil, enabled: true, retention: .forever,
                           now: now.addingTimeInterval(-Double(days) * day))
    }
    check(try history.entries(retention: .forever, now: now).count == 3)
    check(try history.entries(retention: .month, now: now).map(\.text) == ["境界", "中間"])
    check(try history.entries(retention: .week, now: now).map(\.text) == ["境界"])
    try history.record("保存しない", appName: "メモ", enabled: false, retention: .forever, now: now)
    check(try HistoryStore(file: file).entries(retention: .forever, now: now).map(\.text) == ["境界"])
}

@MainActor func microphoneSelectionSurvivesIDChangeAndFallsBackOnRemoval() {
    let suite = "VoiceInputTests.\(UUID().uuidString)"
    let defaults = require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = SettingsStore(defaults: defaults)
    let app = AppCoordinator(engine: TestEngine(), settings: settings)
    let internalMic = InputDevice(id: 10, uid: "internal", name: "内蔵マイク")
    let airPods = InputDevice(id: 21, uid: "airpods", name: "AirPods")
    check(app.resolveSelectedInput(in: [internalMic, airPods]) == nil)
    settings.inputDeviceUID = "airpods"
    check(app.resolveSelectedInput(in: [internalMic, airPods])?.id == 21)
    check(app.resolveSelectedInput(in: [internalMic]) == nil && settings.inputDeviceUID == nil)
    check(app.resolveSelectedInput(in: [internalMic, airPods]) == nil)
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
    await flushHotkeyActions()
    check(actions == [.press, .chord, .press, .release])
}

@MainActor private func flushHotkeyActions() async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        DispatchQueue.main.async { continuation.resume() }
    }
}

private func keyEvent(_ code: Int, down: Bool, flags: CGEventFlags = []) -> CGEvent {
    let event = require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down))
    event.flags = flags
    return event
}

private let rightCommandFlags: CGEventFlags = [.maskCommand, CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK))]

@MainActor func rightCommandAllowsMouseShortcuts() async {
    let monitor = HotkeyMonitor()
    var actions: [HotkeyAction] = []
    monitor.onAction = { actions.append($0) }
    let down = keyEvent(kVK_RightCommand, down: true, flags: rightCommandFlags)
    let up = keyEvent(kVK_RightCommand, down: false)
    let mouse = require(CGEvent(source: nil))
    let types: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown,
                               .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
    for type in types {
        check(!monitor.handle(.flagsChanged, down))
        check(!monitor.handle(type, mouse))
        check(!monitor.handle(.flagsChanged, up))
    }
    await flushHotkeyActions()
    check(actions == types.flatMap { _ in [.press, .chord] })
}

@MainActor func droppedKeyUpDoesNotDisableRecordingKey() async {
    var keyStillDown = true
    let monitor = HotkeyMonitor(isKeyDown: { $0 == CGKeyCode(kVK_ANSI_V) && keyStillDown })
    var actions: [HotkeyAction] = []
    monitor.onAction = { actions.append($0) }
    let down = keyEvent(kVK_RightCommand, down: true, flags: rightCommandFlags)
    let up = keyEvent(kVK_RightCommand, down: false)
    check(!monitor.handle(.keyDown, keyEvent(kVK_ANSI_V, down: true)))
    check(!monitor.handle(.flagsChanged, down))
    check(!monitor.handle(.flagsChanged, up))
    keyStillDown = false
    check(!monitor.handle(.flagsChanged, down))
    check(!monitor.handle(.flagsChanged, up))
    await flushHotkeyActions()
    check(actions == [.press, .release])
}

@MainActor func optionSpaceEndsWhenOptionIsReleasedAndEscapeCanBeConsumed() async {
    let monitor = HotkeyMonitor()
    monitor.hotkey = .optionSpace
    var actions: [HotkeyAction] = []
    monitor.onAction = { actions.append($0) }
    check(monitor.handle(.keyDown, keyEvent(kVK_Space, down: true, flags: .maskAlternate)))
    check(!monitor.handle(.flagsChanged, keyEvent(kVK_Option, down: false)))
    check(monitor.handle(.keyUp, keyEvent(kVK_Space, down: false)))
    monitor.consumesEscape = { true }
    check(monitor.handle(.keyDown, keyEvent(kVK_Escape, down: true)))
    monitor.consumesEscape = { false }
    check(monitor.handle(.keyUp, keyEvent(kVK_Escape, down: false)))
    check(!monitor.handle(.keyDown, keyEvent(kVK_Escape, down: true)))
    check(!monitor.handle(.keyUp, keyEvent(kVK_Escape, down: false)))
    await flushHotkeyActions()
    check(actions == [.press, .release, .cancel, .cancel])
}

private final class UnavailableData: NSObject, NSPasteboardItemDataProvider {
    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {}
}

@MainActor func clipboardSkipsUnavailableTypesAndRestoresReadableData() async {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let inserter = TextInserter(pasteboard: board)
    let promise = NSPasteboard.PasteboardType(require(NSFilePromiseReceiver.readableDraggedTypes.first))
    let missing = NSPasteboard.PasteboardType("local.voiceinput.tests.unavailable")
    let original = NSPasteboardItem()
    let provider = UnavailableData()
    check(original.setString("元のテキスト", forType: .string))
    check(original.setData(Data([1, 2, 3]), forType: .png))
    check(original.setString("未確定ファイル", forType: promise))
    check(original.setDataProvider(provider, forTypes: [missing]))
    check(original.data(forType: missing) == nil)
    let saved = require(inserter.backup([original]).flatMap(\.first))
    check(Set(saved.types) == [.string, .png])
    check(board.writeObjects([original]))
    var posted = false
    check(await inserter.paste("音声入力", delayMs: 0, canPaste: { true }) {
        posted = true
        check(board.string(forType: .string) == "音声入力")
    })
    check(posted)
    check(board.string(forType: .string) == "元のテキスト")
    check(board.pasteboardItems?.first?.data(forType: .png) == Data([1, 2, 3]))
    check(board.pasteboardItems?.first?.data(forType: promise) == nil)
}

@MainActor func oversizedClipboardStillAllowsPaste() async {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let inserter = TextInserter(pasteboard: board)
    let original = NSPasteboardItem()
    check(original.setData(Data(count: 50_000_001), forType: .png))
    check(board.writeObjects([original]))
    var posted = false
    check(await inserter.paste("音声入力", delayMs: 0, canPaste: { true }) { posted = true })
    check(posted)
    check(board.string(forType: .string) == "音声入力")
    check(board.pasteboardItems?.first?.data(forType: .png) == nil)
}

@MainActor func pasteChecksTargetOnceAndPreservesNewCopies() async {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let inserter = TextInserter(pasteboard: board)
    check(board.setString("元のクリップボード", forType: .string))
    var inspections = 0
    check(!(await inserter.paste("音声入力", delayMs: 0, canPaste: {
        inspections += 1
        return false
    }) { fatalError("Ineligible target received a paste") }))
    check(inspections == 1 && board.string(forType: .string) == "元のクリップボード")
    check(await inserter.paste("音声入力", delayMs: 0, canPaste: { true }) {
        board.clearContents()
        check(board.setString("利用者がコピーした内容", forType: .string))
    })
    check(board.string(forType: .string) == "利用者がコピーした内容")
}

@MainActor func permissionsRecoverWithoutOpeningTheMenu() async throws {
    let suite = "VoiceInputTests.\(UUID().uuidString)"
    let defaults = require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = SettingsStore(defaults: defaults)
    settings.model = .large
    settings.mode = .toggle
    var observed = PermissionStatus(accessibility: false, microphone: false, hotkeyRunning: false)
    let app = AppCoordinator(engine: TestEngine(), settings: settings, permissionProbe: { observed })
    defer { app.close() }
    app.start()
    check(app.permissions.warning?.contains("アクセシビリティ") == true)
    let clock = ContinuousClock()
    for status in [
        PermissionStatus(accessibility: true, microphone: false, hotkeyRunning: false),
        PermissionStatus(accessibility: true, microphone: false, hotkeyRunning: true),
        PermissionStatus(accessibility: true, microphone: true, hotkeyRunning: true),
    ] {
        observed = status
        let deadline = clock.now + .seconds(3)
        while app.permissions != status && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        check(app.permissions == status)
        if !status.hotkeyRunning {
            check(app.permissions.warning?.contains("入力監視") == true)
        } else if !status.microphone {
            app.handle(.press)
            app.handle(.release)
            check(app.permissions.warning?.contains("マイク") == true)
            guard case .error = app.state else { fatalError("No microphone error was shown") }
            settings.mode = .hold
            app.handle(.press)
            app.handle(.release)
            guard case .error(let message) = app.state else { fatalError("No microphone error was shown") }
            check(message == app.permissions.warning)
        }
    }
    check(app.permissions.warning == nil && app.state == .idle)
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
