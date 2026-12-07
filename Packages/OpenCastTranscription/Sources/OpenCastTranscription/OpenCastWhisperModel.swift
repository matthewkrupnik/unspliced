import Foundation

/// The local transcription models. The name predates Parakeet: Fast is
/// Whisper tiny.en, Accurate is Parakeet TDT v2 (English), run by
/// `ParakeetTranscriptionService` instead of WhisperKit.
public enum OpenCastWhisperModel: String, CaseIterable, Sendable {
    case tinyEnglish = "openai_whisper-tiny.en"
    case parakeetV2 = "parakeet-tdt-0.6b-v2"

    /// Model folders from earlier releases that nothing uses any more:
    /// deleted from the install store on launch.
    public static let retiredModelIdentifiers = ["openai_whisper-large-v3-v20240930_626MB"]

    public init?(commandLineValue value: String) {
        switch value {
        case "tiny", "tiny.en", Self.tinyEnglish.rawValue:
            self = .tinyEnglish
        case "parakeet", "parakeet-v2", Self.parakeetV2.rawValue:
            self = .parakeetV2
        default:
            return nil
        }
    }

    public var defaultRemoteVersion: String {
        switch self {
        case .tinyEnglish:
            "20260712_49MB-v3-w8"
        case .parakeetV2:
            "ee09c56-v1"
        }
    }

    /// Ships inside the app (`WhisperModels.bundle`) instead of being
    /// downloaded, so it is always installed and can't be deleted.
    public var isBundled: Bool {
        self == .tinyEnglish
    }

    /// Runs through `ParakeetTranscriptionService` rather than WhisperKit.
    public var isParakeet: Bool {
        self == .parakeetV2
    }
}
