import Foundation

protocol EpisodeAudioDownloading: Sendable {
    nonisolated func download(
        from sourceURL: URL,
        to temporaryURL: URL,
        resume: EpisodeDownloadResumeContext?,
        onResponseMetadata: @escaping @MainActor @Sendable (EpisodeDownloadResponseMetadata) -> Void,
        progress: @escaping @MainActor @Sendable (_ bytesReceived: Int64, _ bytesExpected: Int64?) -> Void
    ) async throws

    /// As above; `requiresUnmeteredNetwork` keeps the whole transfer to the paths
    /// `NetworkPathSnapshot.allowsAutomaticDownloads` accepts.
    nonisolated func download(
        from sourceURL: URL,
        to temporaryURL: URL,
        resume: EpisodeDownloadResumeContext?,
        requiresUnmeteredNetwork: Bool,
        onResponseMetadata: @escaping @MainActor @Sendable (EpisodeDownloadResponseMetadata) -> Void,
        progress: @escaping @MainActor @Sendable (_ bytesReceived: Int64, _ bytesExpected: Int64?) -> Void
    ) async throws

    /// Temporary file paths of downloads still running outside this process
    /// (a background session's tasks from an earlier launch).
    nonisolated func liveDetachedTemporaryPaths() async -> Set<String>

    /// Cancels the downloads an earlier process started for these file stems, or all of them for
    /// nil. Once this returns, none of them leaves a finished file or reports a failure.
    nonisolated func cancelDetachedDownloads(stems: Set<String>?)

    /// Hands over, once, why an earlier process's download for this file stem failed.
    nonisolated func takeDetachedFailure(stem: String) -> (any Error)?
}

extension EpisodeAudioDownloading {
    nonisolated func download(
        from sourceURL: URL,
        to temporaryURL: URL,
        resume: EpisodeDownloadResumeContext?,
        requiresUnmeteredNetwork: Bool,
        onResponseMetadata: @escaping @MainActor @Sendable (EpisodeDownloadResponseMetadata) -> Void,
        progress: @escaping @MainActor @Sendable (_ bytesReceived: Int64, _ bytesExpected: Int64?) -> Void
    ) async throws {
        try await download(
            from: sourceURL,
            to: temporaryURL,
            resume: resume,
            onResponseMetadata: onResponseMetadata,
            progress: progress
        )
    }

    nonisolated func cancelDetachedDownloads(stems: Set<String>?) {}

    nonisolated func takeDetachedFailure(stem: String) -> (any Error)? {
        nil
    }

    nonisolated func liveDetachedTemporaryPaths() async -> Set<String> {
        []
    }
}
