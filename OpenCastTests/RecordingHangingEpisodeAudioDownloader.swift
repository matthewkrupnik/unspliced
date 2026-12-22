import Foundation
@testable import OpenCast

nonisolated final class RecordingHangingEpisodeAudioDownloader: EpisodeAudioDownloading, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedRequestCount = 0
    private var recordedUnmeteredRequirements: [Bool] = []

    nonisolated func download(
        from sourceURL: URL,
        to temporaryURL: URL,
        resume: EpisodeDownloadResumeContext?,
        onResponseMetadata: @escaping @MainActor @Sendable (EpisodeDownloadResponseMetadata) -> Void,
        progress: @escaping @MainActor @Sendable (_ bytesReceived: Int64, _ bytesExpected: Int64?) -> Void
    ) async throws {
        lock.withLock {
            recordedRequestCount += 1
        }
        await onResponseMetadata(EpisodeDownloadResponseMetadata(entityTag: "request-test", lastModified: nil))
        while true {
            try Task.checkCancellation()
            try await Task.sleep(for: .seconds(1))
        }
    }

    nonisolated func download(
        from sourceURL: URL,
        to temporaryURL: URL,
        resume: EpisodeDownloadResumeContext?,
        requiresUnmeteredNetwork: Bool,
        onResponseMetadata: @escaping @MainActor @Sendable (EpisodeDownloadResponseMetadata) -> Void,
        progress: @escaping @MainActor @Sendable (_ bytesReceived: Int64, _ bytesExpected: Int64?) -> Void
    ) async throws {
        lock.withLock {
            recordedUnmeteredRequirements.append(requiresUnmeteredNetwork)
        }
        try await download(
            from: sourceURL,
            to: temporaryURL,
            resume: resume,
            onResponseMetadata: onResponseMetadata,
            progress: progress
        )
    }

    nonisolated var requestCount: Int {
        lock.withLock { recordedRequestCount }
    }

    /// Whether each download, in order, had to stay off expensive and constrained networks.
    nonisolated var unmeteredRequirements: [Bool] {
        lock.withLock { recordedUnmeteredRequirements }
    }
}
