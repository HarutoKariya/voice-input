import Darwin
import FluidAudio
import Foundation
import VoiceInputCore

struct Options {
    static let usage = "使い方: VoiceInputCLI [--model nano|2b] [--mode clean|verbatim] [--cpu-gpu] 音声ファイル..."
    var model = VoiceModel.nano
    var style = TranscriptStyle.clean
    var gpu = false
    var files: [String] = []

    init?(_ arguments: [String]) {
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--model":
                guard let value = iterator.next().flatMap(VoiceModel.init(rawValue:))
                else { return nil }
                model = value
            case "--mode":
                guard let value = iterator.next().flatMap(TranscriptStyle.init(rawValue:))
                else { return nil }
                style = value
            case "--cpu-gpu":
                gpu = true
            default:
                guard !argument.hasPrefix("-") else { return nil }
                files.append(argument)
            }
        }
        guard !files.isEmpty else { return nil }
    }
}

func reportMemory(_ label: String) {
    if let bytes = SystemInfo.currentPhysicalFootprintBytes() {
        print(String(format: "%@ physical footprint: %.1f MiB", label, Double(bytes) / 1_048_576))
    }
}

if CommandLine.arguments.dropFirst().contains("--help") {
    print(Options.usage)
    exit(0)
}

guard let options = Options(Array(CommandLine.arguments.dropFirst())) else {
    FileHandle.standardError.write(Data((Options.usage + "\n").utf8))
    exit(2)
}

do {
    let engine = FluidAudioEngine(useGPU: options.gpu)
    let loadStart = ProcessInfo.processInfo.systemUptime
    try await engine.prepare(model: options.model)
    print(String(format: "%@ / %@ load: %.3f s", options.model.rawValue, options.style.rawValue,
                 ProcessInfo.processInfo.systemUptime - loadStart))
    reportMemory("Loaded")
    for file in options.files {
        let audio = try AudioConverter().resampleAudioFile(path: file)
        let start = ProcessInfo.processInfo.systemUptime
        let text = try await engine.transcribe(audio, style: options.style)
        print(String(format: "%@ audio: %.3f s, inference: %.3f s", file, Double(audio.count) / 16_000,
                     ProcessInfo.processInfo.systemUptime - start))
        print(text)
        reportMemory("After inference")
    }
    await engine.unload()
    reportMemory("Unloaded")
    var usage = rusage()
    if getrusage(RUSAGE_SELF, &usage) == 0 {
        print(String(format: "Peak RSS: %.1f MiB", Double(usage.ru_maxrss) / 1_048_576))
    }
} catch {
    FileHandle.standardError.write(Data(("音声認識エラー: \(error)\n").utf8))
    exit(1)
}
