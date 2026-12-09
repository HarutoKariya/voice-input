// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "VoiceInput",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(
            url: "https://github.com/FluidInference/FluidAudio.git",
            revision: "4f2da071b5c4d2fd948676163fb55a4a78e5de3c",
            traits: []
        ),
    ],
    targets: [
        .executableTarget(name: "VoiceInputApp", dependencies: ["VoiceInputAppSupport"], path: "Sources/VoiceInputLauncher"),
        .target(name: "VoiceInputAppSupport", dependencies: ["VoiceInputCore"], path: "Sources/VoiceInputApp"),
        .target(
            name: "VoiceInputCore",
            dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]
        ),
        .executableTarget(
            name: "VoiceInputCLI",
            dependencies: ["VoiceInputCore", .product(name: "FluidAudio", package: "FluidAudio")]
        ),
        .executableTarget(
            name: "VoiceInputChecks", dependencies: ["VoiceInputAppSupport", "VoiceInputCore"],
            path: "Tests/VoiceInputTests"
        ),
    ]
)
