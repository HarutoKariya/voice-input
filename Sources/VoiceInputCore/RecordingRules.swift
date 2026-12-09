import Accelerate

public enum RecordingRules {
    public static let sampleRate = 16_000
    public static let maximumSeconds = 300
    public static let minimumHoldSeconds = 0.3

    public static func isSilent(_ samples: [Float]) -> Bool {
        samples.isEmpty || vDSP.rootMeanSquare(samples) < 0.001
    }
}
