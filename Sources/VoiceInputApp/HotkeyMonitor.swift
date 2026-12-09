import AppKit
import Carbon
import CoreGraphics
import IOKit.hidsystem

package enum Hotkey: String, CaseIterable {
    case rightCommand, rightOption, optionSpace

    var title: String {
        switch self {
        case .rightCommand: "右 Command"
        case .rightOption: "右 Option"
        case .optionSpace: "Option ＋ Space"
        }
    }

    var keyCode: Int64 {
        switch self {
        case .rightCommand: Int64(kVK_RightCommand)
        case .rightOption: Int64(kVK_RightOption)
        case .optionSpace: Int64(kVK_Space)
        }
    }

    var sideMask: UInt64 {
        switch self {
        case .rightCommand: UInt64(NX_DEVICERCMDKEYMASK)
        case .rightOption: UInt64(NX_DEVICERALTKEYMASK)
        case .optionSpace: 0
        }
    }
}

package enum HotkeyAction { case press, release, chord, cancel }

@MainActor package final class HotkeyMonitor {
    package init() {}
    package var onAction: ((HotkeyAction) -> Void)?
    var hotkey = Hotkey.rightCommand {
        didSet { pressed = false }
    }
    private var pressed = false
    private var heldKeys: Set<Int64> = []
    private var suppressSpaceKeyUp = false
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil else { return }
        let mask = [CGEventType.flagsChanged, .keyDown, .keyUp].reduce(CGEventMask(0)) {
            $0 | (1 << $1.rawValue)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                nonisolated(unsafe) let callbackEvent = event
                let swallow = MainActor.assumeIsolated {
                    let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(context).takeUnretainedValue()
                    return monitor.handle(type, callbackEvent)
                }
                return swallow ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        pressed = false
        heldKeys.removeAll()
        suppressSpaceKeyUp = false
    }

    private func emit(_ action: HotkeyAction) {
        // Start/stop AVAudioEngine outside the event tap callback.
        DispatchQueue.main.async { [weak self] in self?.onAction?(action) }
    }

    package func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            pressed = false
            heldKeys.removeAll()
            suppressSpaceKeyUp = false
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            emit(.cancel)
            return false
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyDown { heldKeys.insert(code) }
        if type == .keyUp { heldKeys.remove(code) }
        let modifiers = event.flags.intersection([.maskAlternate, .maskCommand, .maskControl, .maskShift, .maskSecondaryFn])
        if type == .keyUp && code == kVK_Space && suppressSpaceKeyUp {
            suppressSpaceKeyUp = false
            if pressed && hotkey == .optionSpace {
                pressed = false
                emit(.release)
            }
            return true
        }
        if type == .keyDown && code == kVK_Space && suppressSpaceKeyUp { return true }
        if hotkey == .optionSpace && type == .keyDown && code == hotkey.keyCode
            && modifiers == .maskAlternate && heldKeys.count == 1 {
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                pressed = true
                suppressSpaceKeyUp = true
                emit(.press)
            }
            return suppressSpaceKeyUp
        }
        if hotkey != .optionSpace && type == .flagsChanged && code == hotkey.keyCode {
            let down = event.flags.rawValue & hotkey.sideMask != 0
            let ownFlag: CGEventFlags = hotkey == .rightCommand ? .maskCommand : .maskAlternate
            let leftMask = hotkey == .rightCommand ? UInt64(NX_DEVICELCMDKEYMASK) : UInt64(NX_DEVICELALTKEYMASK)
            if !down && pressed {
                pressed = false
                emit(.release)
            } else if down && !pressed && modifiers == ownFlag && event.flags.rawValue & leftMask == 0
                && heldKeys.isEmpty {
                pressed = true
                emit(.press)
            }
            return false
        }
        if type == .keyDown && code == kVK_Escape {
            pressed = false
            emit(.cancel)
        } else if pressed && (type == .keyDown || type == .flagsChanged) {
            pressed = false
            emit(.chord)
        }
        return false
    }
}
