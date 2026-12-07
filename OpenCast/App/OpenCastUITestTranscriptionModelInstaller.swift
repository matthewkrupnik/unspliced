import Foundation
import OpenCastTranscription

/// `install` must durably flip the installed flag: the plan resolver re-checks
/// `installedSummary(model:version:)`, and a fake that still throws there
/// spins the request coordinator on the main actor and hangs the app.
final class OpenCastUITestTranscriptionModelInstaller: TranscriptionModelInstalling, @unchecked Sendable {
    private let lock = NSLock()
    private var installed: Bool

    init(isInstalled: Bool) {
        installed = isInstalled
    }

    func installedSummary(model: OpenCastWhisperModel, version: String) throws -> OpenCastWhisperModelInstalledSummary {
        // A bundled model ships with the app, installed or not.
        guard model.isBundled || lock.withLock({ installed }) else {
            throw OpenCastTranscriptionError.modelNotInstalled(
                modelIdentifier: model.rawValue,
                version: version
            )
        }
        return summary(for: model)
    }

    func fetchManifest() async throws -> RemoteWhisperModelManifest {
        RemoteWhisperModelManifest(
            schemaVersion: 1,
            generatedAt: "2026-06-29T00:00:00Z",
            models: OpenCastWhisperModel.allCases.map { model in
                remoteModel(summary: summary(for: model))
            }
        )
    }

    func install(
        manifest: RemoteWhisperModelManifest,
        model: OpenCastWhisperModel,
        version: String,
        progress: OpenCastWhisperModelInstallProgressHandler?
    ) async throws -> OpenCastWhisperModelInstalledSummary {
        lock.withLock { installed = true }
        return summary(for: model)
    }

    func deleteInstalledModel(model: OpenCastWhisperModel, version: String) throws {
        lock.withLock { installed = false }
    }

    private func summary(for model: OpenCastWhisperModel) -> OpenCastWhisperModelInstalledSummary {
        switch model {
        case .tinyEnglish:
            OpenCastWhisperModelInstalledSummary(
                modelIdentifier: model.rawValue,
                version: model.defaultRemoteVersion,
                totalByteCount: 49_616_040,
                treeSHA256: "b0e6292a712a36da8cde88e49a8b79eb9ab3ca9f676b519c42c676ac0ceed422"
            )
        case .parakeetV2:
            OpenCastWhisperModelInstalledSummary(
                modelIdentifier: model.rawValue,
                version: model.defaultRemoteVersion,
                totalByteCount: 464_432_009,
                treeSHA256: "a477e0342ff537ace9c7bdfc9ea33777afb5d1dea440507c9b14b37c5e62c0fd"
            )
        }
    }

    private func remoteModel(summary: OpenCastWhisperModelInstalledSummary) -> RemoteWhisperModel {
        RemoteWhisperModel(
            modelID: summary.modelIdentifier,
            version: summary.version,
            modelFolder: "model",
            tokenizerFolder: "tokenizer",
            totalByteCount: summary.totalByteCount,
            treeSHA256: summary.treeSHA256,
            files: []
        )
    }
}
