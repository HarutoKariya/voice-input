import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation
import VoiceInputCore

// Each engine owns a buffer. A late callback from a stopped engine cannot
// contaminate the next recording.
private final class RecordingBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let converter: AVAudioConverter
    private var output: AVAudioPCMBuffer
    private var samples: [Float] = []
    private var currentLevel: Float = 0
    private var stopped = false
    private let limit = RecordingRules.maximumSeconds * RecordingRules.sampleRate

    init?(source: AVAudioFormat, frames: AVAudioFrameCount) {
        guard source.sampleRate > 0, source.channelCount > 0,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: Double(RecordingRules.sampleRate),
                                         channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: source, to: format)
        else { return nil }
        let capacity = AVAudioFrameCount(ceil(Double(frames) * format.sampleRate / source.sampleRate)) + 256
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        self.converter = converter
        self.output = output
    }

    func append(_ input: AVAudioPCMBuffer) {
        lock.withLock {
            guard !stopped, samples.count < limit, input.format == converter.inputFormat else { return }
            let ratio = converter.outputFormat.sampleRate / input.format.sampleRate
            let capacity = AVAudioFrameCount(ceil(Double(input.frameLength) * ratio)) + 256
            if capacity > output.frameCapacity {
                guard let expanded = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)
                else { return }
                output = expanded
            }
            nonisolated(unsafe) var supplied = false
            nonisolated(unsafe) let pcm = input
            let status = converter.convert(to: output, error: nil) { _, status in
                guard !supplied else {
                    status.pointee = .noDataNow
                    return nil
                }
                supplied = true
                status.pointee = .haveData
                return pcm
            }
            let count = min(Int(output.frameLength), limit - samples.count)
            guard status != .error, count > 0, let channels = output.floatChannelData else { return }
            let frames = UnsafeBufferPointer(start: channels[0], count: count)
            currentLevel = frames.reduce(0) { max($0, abs($1)) }
            samples.append(contentsOf: frames)
        }
    }

    func take() -> [Float] {
        lock.withLock {
            stopped = true
            let recorded = samples
            samples.removeAll()
            return recorded
        }
    }

    var level: Float { lock.withLock { currentLevel } }
}

@MainActor final class AudioRecorder {
    private var engine: AVAudioEngine?
    private var buffer: RecordingBuffer?
    private var observer: NSObjectProtocol?
    var onDeviceChange: (() -> Void)?
    var level: Float { buffer?.level ?? 0 }

    func start(device: InputDevice?) throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        if let device {
            guard let unit = input.audioUnit else { throw CocoaError(.featureUnsupported) }
            var id = device.id
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global,
                                              0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        }
        let source = input.outputFormat(forBus: 0)
        let frames: AVAudioFrameCount = 1_024
        guard let buffer = RecordingBuffer(source: source, frames: frames) else {
            throw CocoaError(.featureUnsupported)
        }
        input.installTap(onBus: 0, bufferSize: frames, format: source) { pcm, _ in
            buffer.append(pcm)
        }
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        self.engine = engine
        self.buffer = buffer
        let engineID = ObjectIdentifier(engine)
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.engine.map(ObjectIdentifier.init) == engineID else { return }
                self.onDeviceChange?()
            }
        }
    }

    func stop() -> [Float] {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        let samples = buffer?.take() ?? []
        buffer = nil
        return samples
    }
}
