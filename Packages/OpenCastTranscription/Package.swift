// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "OpenCastTranscription",
    platforms: [
        .iOS(.v27),
        .macOS(.v27)
    ],
    products: [
        .library(name: "OpenCastTranscription", targets: ["OpenCastTranscription"]),
        .executable(name: "OpenCastTranscriptionExport", targets: ["OpenCastTranscriptionExport"])
    ],
    dependencies: [
        // Parakeet runtime for the downloadable Accurate model. No traits: ASR only,
        // without TTS, diarization or the prebuilt text-normalization binary.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.5", traits: [])
    ],
    targets: [
        .target(
            name: "ArgmaxCore",
            swiftSettings: swift63Settings()
        ),
        .target(
            name: "WhisperKit",
            dependencies: ["ArgmaxCore"],
            swiftSettings: swift63Settings()
        ),
        .target(
            name: "OpenCastTranscription",
            dependencies: [
                "WhisperKit",
                .product(name: "FluidAudio", package: "FluidAudio")
            ],
            exclude: [
                "Resources/Models",
                "Resources/Tokenizers"
            ],
            resources: [
                .copy("Resources/Licenses")
            ],
            swiftSettings: swift63Settings()
        ),
        .executableTarget(
            name: "OpenCastTranscriptionExport",
            dependencies: ["OpenCastTranscription"],
            swiftSettings: swift63Settings()
        ),
        .testTarget(
            name: "OpenCastTranscriptionTests",
            dependencies: [
                "ArgmaxCore",
                "WhisperKit",
                "OpenCastTranscription",
                .product(name: "FluidAudio", package: "FluidAudio")
            ],
            // No `resources:` here on purpose: a test-target resource bundle
            // generates a test-local `Bundle.module` that shadows the main
            // module's and breaks the resource-bundle tests.
            swiftSettings: swift63Settings()
        )
    ],
    swiftLanguageModes: [.v6]
)

func swift63Settings() -> [SwiftSetting] {
    [
        .swiftLanguageMode(.v6),
        .enableUpcomingFeature("InferIsolatedConformances"),
        .enableUpcomingFeature("NonisolatedNonsendingByDefault")
    ]
}
