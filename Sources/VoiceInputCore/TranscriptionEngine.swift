import Foundation
import CoreML
import FluidAudio

public enum VoiceModel: String, CaseIterable, Sendable {
    case nano
    case large = "2b"

    var cohere: CohereAsrConfig.Model {
        self == .nano ? .transcribe2Nano : .transcribe2
    }
}

public enum TranscriptStyle: String, Sendable {
    case clean
    case verbatim
}

public protocol TranscriptionEngine: Sendable {
    func prepare(model: VoiceModel, progress: (@Sendable (Int, Int) -> Void)?) async throws
    func transcribe(_ samples: [Float], style: TranscriptStyle) async throws -> String
    func unload() async
}

public actor FluidAudioEngine: TranscriptionEngine {
    private var loaded: CoherePipeline.LoadedModels?
    private let pipeline = CoherePipeline()
    private let computeUnits: MLComputeUnits

    public init(useGPU: Bool = false) {
        computeUnits = useGPU ? .cpuAndGPU : .cpuAndNeuralEngine
    }

    package static func suppressVerboseLogs() {
        AppLogger.minimumLevel = .warning
    }

    public func prepare(model: VoiceModel, progress: (@Sendable (Int, Int) -> Void)? = nil) async throws {
        guard loaded?.model != model.cohere else { return }
        loaded = nil
        let repo = model.cohere.repo
        let cache = URL.applicationSupportDirectory.appending(path: "VoiceInput/Models")
        let directory = cache.appending(path: repo.folderName)
        let units = computeUnits
        loaded = try await ModelHub.loadWithRecovery(
            repo, directory: cache, requiredFiles: ModelNames.CohereTranscribe.requiredModelsWithWordTimestamps,
            progressHandler: { update in
                if case let .downloading(done, total) = update.phase {
                    progress?(done, total)
                }
            }
        ) {
            try await CoherePipeline.loadModels(
                encoderDir: directory, decoderDir: directory, vocabDir: directory,
                model: model.cohere, decoderVariant: .v4, computeUnits: units, wordTimestamps: false
            )
        }
    }

    public func transcribe(_ samples: [Float], style: TranscriptStyle) async throws -> String {
        guard let loaded else { throw CocoaError(.fileReadNoSuchFile) }
        let result = try await pipeline.transcribeLong(
            audio: samples, models: loaded, language: .japanese,
            transcriptMode: style == .clean ? .clean : .verbatim,
            chunking: .automatic, skipSilentWindows: true
        )
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func unload() {
        loaded = nil
    }
}
