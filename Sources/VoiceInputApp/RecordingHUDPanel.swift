import AppKit

@MainActor final class RecordingHUDPanel {
    private let panel: NSPanel
    private let label = NSTextField(labelWithString: "")
    private let meter = NSProgressIndicator()
    private let spinner = NSProgressIndicator()
    private var clock: Timer?
    private var started: TimeInterval = 0

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 184, height: 44),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .withinWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 13
        background.layer?.masksToBounds = true
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        meter.isIndeterminate = false
        meter.controlSize = .small
        meter.maxValue = 1
        spinner.style = .spinning
        spinner.controlSize = .small
        let stack = NSStackView(views: [spinner, label, meter])
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            meter.widthAnchor.constraint(equalToConstant: 60),
        ])
        panel.contentView = background
    }

    func recording(level: @escaping @MainActor () -> Float) {
        clock?.invalidate()
        started = ProcessInfo.processInfo.systemUptime
        label.stringValue = "録音 0:00"
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        meter.doubleValue = 0
        meter.isHidden = false
        show()
        let clock = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let elapsed = Int(ProcessInfo.processInfo.systemUptime - self.started)
                self.label.stringValue = String(format: "録音 %d:%02d", elapsed / 60, elapsed % 60)
                self.meter.doubleValue = min(1, Double(level()) * 3)
            }
        }
        self.clock = clock
        RunLoop.main.add(clock, forMode: .common)
    }

    func transcribing() {
        clock?.invalidate()
        clock = nil
        label.stringValue = "文字起こし中"
        meter.isHidden = true
        spinner.isHidden = false
        spinner.startAnimation(nil)
        show()
    }

    func hide() {
        clock?.invalidate()
        clock = nil
        spinner.stopAnimation(nil)
        panel.orderOut(nil)
    }

    private func show() {
        if !panel.isVisible {
            let pointer = NSEvent.mouseLocation
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main {
                let frame = screen.visibleFrame
                panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.minY + 28))
            }
            panel.orderFrontRegardless()
        }
    }
}
