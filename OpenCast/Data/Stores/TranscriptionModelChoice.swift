import Foundation
import OpenCastTranscription

enum TranscriptionModelChoice: String, CaseIterable, Hashable, Identifiable, Sendable {
    // Raw values are persisted in LocalPreferenceRecord; do not rename. Accurate
    // was Whisper large-v3 before Parakeet replaced it, hence its raw value.
    case fastTinyEnglish = "fastTinyEnglish"
    case accurateParakeet = "accurateLargeV3"

    static let defaultChoice: TranscriptionModelChoice = .fastTinyEnglish

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .fastTinyEnglish:
            "Fast"
        case .accurateParakeet:
            "Accurate"
        }
    }

    var detail: String {
        switch self {
        case .fastTinyEnglish:
            "Built-in tiny English model; no download, lower accuracy."
        case .accurateParakeet:
            "Downloaded Parakeet model; English, much higher accuracy and faster than Fast."
        }
    }

    var model: OpenCastWhisperModel {
        switch self {
        case .fastTinyEnglish:
            .tinyEnglish
        case .accurateParakeet:
            .parakeetV2
        }
    }

    var defaultVersion: String {
        model.defaultRemoteVersion
    }
}
