import OpenCastTranscription

protocol TranscriptionModelInstalling: Sendable {
    func installedSummary(model: OpenCastWhisperModel, version: String) throws -> OpenCastWhisperModelInstalledSummary
    func fetchManifest() async throws -> RemoteWhisperModelManifest
    func install(
        manifest: RemoteWhisperModelManifest,
        model: OpenCastWhisperModel,
        version: String,
        progress: OpenCastWhisperModelInstallProgressHandler?
    ) async throws -> OpenCastWhisperModelInstalledSummary
    func deleteInstalledModel(model: OpenCastWhisperModel, version: String) throws
    /// Removes downloads of models earlier releases used (Whisper large-v3).
    func deleteRetiredModels() throws
    /// Removes the staged files of installs an earlier launch never finished.
    func deleteAbandonedInstalls() async
}

extension TranscriptionModelInstalling {
    func deleteRetiredModels() throws {}
    func deleteAbandonedInstalls() async {}
}
