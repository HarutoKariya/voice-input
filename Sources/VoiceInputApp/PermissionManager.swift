import AppKit
import AVFoundation
@preconcurrency import ApplicationServices

package struct PermissionStatus: Equatable {
    package let accessibility: Bool
    package let microphone: Bool
    package let hotkeyRunning: Bool

    package init(accessibility: Bool, microphone: Bool, hotkeyRunning: Bool) {
        self.accessibility = accessibility
        self.microphone = microphone
        self.hotkeyRunning = hotkeyRunning
    }

    static let microphoneWarning = "マイクの許可が必要です。メニューの「マイクを許可…」を選んでください。"

    package var warning: String? {
        if !accessibility { return "アクセシビリティの許可が必要です。" }
        if !hotkeyRunning { return "録音キーを監視できません。入力監視の設定を確認してください。" }
        if !microphone { return Self.microphoneWarning }
        return nil
    }
}

@MainActor enum PermissionManager {
    static var microphone: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    static var accessibility: Bool { AXIsProcessTrusted() }

    static func requestMicrophone() async {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        } else if !microphone {
            openSettings("Privacy_Microphone")
        }
    }

    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        openSettings("Privacy_Accessibility")
    }

    static func openSettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
