// swift-tools-version: 6.0
import PackageDescription

// Everything testable lives here; the app target is SwiftUI views and wiring.
// `make ios-engine` builds the engine into ../Build/OpenCaptionsEngine.xcframework.
let package = Package(
    name: "OpenCaptionsKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "OpenCaptionsKit", targets: ["OpenCaptionsKit"]),
        .library(name: "OpenCaptionsTranscription", targets: ["OpenCaptionsTranscription"]),
    ],
    dependencies: [
        // Pinned exactly: a transcription change should be a deliberate bump.
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift.git", exact: "1.1.0"),
        // Parakeet and Cohere Transcribe 2 (Core ML). Pinned for the same reason; its transcribe API has changed
        // between releases. A commit after 0.18.6: the first with Transcribe 2's word times (#1240) and its fix for
        // Neural Engines that decoded garbage (#1243). Move to the next release that has both.
        .package(
            url: "https://github.com/FluidInference/FluidAudio.git", revision: "4f2da071b5c4d2fd948676163fb55a4a78e5de3c"),
    ],
    targets: [
        .binaryTarget(name: "OpenCaptionsEngine", path: "../Build/OpenCaptionsEngine.xcframework"),
        .target(
            name: "OpenCaptionsKit", dependencies: ["OpenCaptionsEngine"],
            resources: [.process("Resources")]),
        // WhisperKit and FluidAudio live in their own target so the core tests do not build them.
        .target(
            name: "OpenCaptionsTranscription",
            dependencies: [
                "OpenCaptionsKit",
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
                .product(name: "FluidAudio", package: "FluidAudio"),
            ]
        ),
        .testTarget(
            name: "OpenCaptionsTranscriptionTests",
            dependencies: ["OpenCaptionsTranscription"]
        ),
        .testTarget(
            name: "OpenCaptionsKitTests",
            dependencies: ["OpenCaptionsKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
