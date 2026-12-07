import Foundation
@testable import OpenCastTranscription
import Testing

@Suite("OpenCast transcription resources")
struct OpenCastTranscriptionResourceTests {
    @Test("No transcription models are bundled")
    func noTranscriptionModelsAreBundled() {
        #expect(Bundle.module.url(forResource: "Models", withExtension: nil) == nil)
        #expect(Bundle.module.url(forResource: "Tokenizers", withExtension: nil) == nil)
    }

    @Test("License resources remain bundled")
    func licenseResourcesRemainBundled() throws {
        let licenseURL = try #require(Bundle.module.url(
            forResource: "OpenAI-Whisper-LICENSE",
            withExtension: nil,
            subdirectory: "Licenses"
        ))

        #expect(FileManager.default.fileExists(atPath: licenseURL.path))
    }

    @Test("Supported model identities are remote models")
    func supportedModelIdentitiesAreRemoteModels() {
        #expect(OpenCastWhisperModel.allCases == [.tinyEnglish, .parakeetV2])
        #expect(OpenCastWhisperModel.parakeetV2.defaultRemoteVersion == OpenCastPinnedWhisperModelManifest.parakeetV2.version)
        #expect(OpenCastWhisperModel.parakeetV2.rawValue == OpenCastPinnedWhisperModelManifest.parakeetV2.modelID)
    }

    @Test("Command-line model aliases parse consistently")
    func commandLineModelAliasesParseConsistently() {
        #expect(OpenCastWhisperModel(commandLineValue: "tiny") == .tinyEnglish)
        #expect(OpenCastWhisperModel(commandLineValue: "parakeet") == .parakeetV2)
        #expect(OpenCastWhisperModel(commandLineValue: OpenCastWhisperModel.parakeetV2.rawValue) == .parakeetV2)
        #expect(OpenCastWhisperModel(commandLineValue: "large-v3") == nil)
        #expect(OpenCastWhisperModel(commandLineValue: "medium") == nil)
    }
}
