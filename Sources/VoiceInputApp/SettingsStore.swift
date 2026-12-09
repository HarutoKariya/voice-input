import Foundation
import VoiceInputCore

package enum RecordingMode: String, CaseIterable {
    case hold, toggle

    var title: String {
        self == .hold ? "押している間だけ録音" : "押して開始／もう一度押して終了"
    }
}

@MainActor package final class SettingsStore {
    private let defaults: UserDefaults

    package init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    package var mode: RecordingMode {
        get { defaults.string(forKey: "recordingMode").flatMap(RecordingMode.init(rawValue:)) ?? .hold }
        set { defaults.set(newValue.rawValue, forKey: "recordingMode") }
    }

    package var hotkey: Hotkey {
        get { defaults.string(forKey: "hotkey").flatMap(Hotkey.init(rawValue:)) ?? .rightCommand }
        set { defaults.set(newValue.rawValue, forKey: "hotkey") }
    }

    package var model: VoiceModel {
        get { defaults.string(forKey: "model").flatMap(VoiceModel.init(rawValue:)) ?? .nano }
        set { defaults.set(newValue.rawValue, forKey: "model") }
    }

    package var style: TranscriptStyle {
        get { defaults.bool(forKey: "keepFillers") ? .verbatim : .clean }
        set { defaults.set(newValue == .verbatim, forKey: "keepFillers") }
    }

    package var savesHistory: Bool {
        get { defaults.object(forKey: "saveHistory") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "saveHistory") }
    }

    package var historyRetention: HistoryRetention {
        get { defaults.string(forKey: "historyRetention").flatMap(HistoryRetention.init(rawValue:)) ?? .month }
        set { defaults.set(newValue.rawValue, forKey: "historyRetention") }
    }

    package var inputDeviceUID: String? {
        get { defaults.string(forKey: "inputDeviceUID") }
        set { defaults.set(newValue, forKey: "inputDeviceUID") }
    }

    package var pasteDelayMs: Int {
        get { (100...500).contains(defaults.integer(forKey: "pasteDelayMs")) ? defaults.integer(forKey: "pasteDelayMs") : 180 }
        set { defaults.set(min(500, max(100, newValue)), forKey: "pasteDelayMs") }
    }
}

extension VoiceModel {
    var title: String { self == .nano ? "Nano（軽量）" : "2B（高精度）" }
}
