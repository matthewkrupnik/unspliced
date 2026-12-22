import Foundation
import OpenCastCore
import OpenCastTranscription
import SwiftData
import Testing
@testable import OpenCast

@MainActor
@Suite("Episode transcript improvement", .serialized)
struct EpisodeTranscriptImprovementCoordinatorTests {
    @Test("Improve completes with an Apple Speech transcript")
    func improveCompletesWithAppleSpeechTranscript() async throws {
        let harness = try await makeHarness { request in
            completedStream(for: request)
        }

        harness.coordinator.start(
            episode: harness.episode,
            downloadRecord: harness.downloadRecord,
            localFileURL: harness.localFileURL,
            podcastLanguageCode: nil,
            modelContext: harness.context
        )

        #expect(await waitUntil { harness.coordinator.phase == .completed })
        let record = try #require(harness.transcriptions.record(for: harness.episode.episodeID))
        #expect(record.state == .completed)
        #expect(record.modelIdentifier != harness.priorModelIdentifier)
        #expect(harness.transcriptions.document(for: harness.episode.episodeID)?.modelIdentifier == record.modelIdentifier)
        #expect(harness.transcriber.requests.map(\.engine) == [.whisper, .appleSpeech])
    }

    @Test("Backgrounding interrupt restores Whisper and reports interrupted")
    func backgroundingInterruptRestoresWhisperAndReportsInterrupted() async throws {
        let harness = try await makeHarness { _ in
            hangingStream()
        }

        harness.coordinator.start(
            episode: harness.episode,
            downloadRecord: harness.downloadRecord,
            localFileURL: harness.localFileURL,
            podcastLanguageCode: nil,
            modelContext: harness.context
        )
        #expect(await waitUntil { harness.transcriber.requests.count == 2 })

        harness.transcriptions.interruptActiveJob(modelContext: harness.context)

        #expect(await waitUntil { harness.coordinator.phase == .interrupted })
        let record = try #require(harness.transcriptions.record(for: harness.episode.episodeID))
        #expect(record.state == .completed)
        #expect(record.modelIdentifier == harness.priorModelIdentifier)
        #expect(harness.transcriptions.document(for: harness.episode.episodeID) != nil)

        harness.coordinator.acknowledgeTerminal()
        #expect(harness.coordinator.phase == .idle)
        #expect(harness.coordinator.episodeID == nil)
    }

    @Test("Cancel keeps the current transcript and returns to idle")
    func cancelKeepsCurrentTranscriptAndReturnsToIdle() async throws {
        let harness = try await makeHarness { _ in
            hangingStream()
        }

        harness.coordinator.start(
            episode: harness.episode,
            downloadRecord: harness.downloadRecord,
            localFileURL: harness.localFileURL,
            podcastLanguageCode: nil,
            modelContext: harness.context
        )
        #expect(await waitUntil { harness.transcriber.requests.count == 2 })

        harness.coordinator.cancel(modelContext: harness.context)

        #expect(harness.coordinator.phase == .idle)
        #expect(await waitUntil {
            harness.transcriptions.record(for: harness.episode.episodeID)?.state == .completed
                && !harness.transcriptions.hasActiveJob
        })
        let record = try #require(harness.transcriptions.record(for: harness.episode.episodeID))
        #expect(record.modelIdentifier == harness.priorModelIdentifier)
    }

    @Test("A failed improve restores Whisper and surfaces the failure")
    func failedImproveRestoresWhisperAndSurfacesFailure() async throws {
        let harness = try await makeHarness { _ in
            failingStream(message: "Deterministic improve failure")
        }

        harness.coordinator.start(
            episode: harness.episode,
            downloadRecord: harness.downloadRecord,
            localFileURL: harness.localFileURL,
            podcastLanguageCode: nil,
            modelContext: harness.context
        )

        #expect(await waitUntil { harness.coordinator.phase == .failed("Deterministic improve failure") })
        let record = try #require(harness.transcriptions.record(for: harness.episode.episodeID))
        #expect(record.state == .completed)
        #expect(record.modelIdentifier == harness.priorModelIdentifier)
    }

    @Test("Improve does not start while another transcription job is active")
    func improveDoesNotStartWhileAnotherJobIsActive() async throws {
        let harness = try await makeHarness { _ in
            hangingStream()
        }
        harness.transcriptions.startTranscription(
            harness.episode,
            downloadRecord: harness.downloadRecord,
            localFileURL: harness.localFileURL,
            engine: .whisper,
            modelIdentity: EpisodeTranscriptionModelIdentity(
                modelIdentifier: OpenCastWhisperModel.parakeetV2.rawValue,
                version: OpenCastWhisperModel.parakeetV2.defaultRemoteVersion,
                treeSHA256: String(repeating: "b", count: 64)
            ),
            languageCode: "en",
            modelContext: harness.context
        )
        #expect(await waitUntil { harness.transcriptions.hasActiveJob })

        harness.coordinator.start(
            episode: harness.episode,
            downloadRecord: harness.downloadRecord,
            localFileURL: harness.localFileURL,
            podcastLanguageCode: nil,
            modelContext: harness.context
        )

        #expect(harness.coordinator.phase == .failed("Another transcription is in progress."))
        #expect(harness.coordinator.episodeID == harness.episode.episodeID)

        harness.transcriptions.cancelTranscription(
            episodeID: harness.episode.episodeID,
            modelContext: harness.context
        )
        #expect(await waitUntil { !harness.transcriptions.hasActiveJob })
    }

    @Test("Improve runs again after Stop during the transcription")
    func improveRunsAgainAfterStopDuringTranscription() async throws {
        let script = ImproveScript()
        let harness = try await makeHarness { request in
            script.hangs ? hangingStream() : completedStream(for: request)
        }
        start(harness)
        #expect(await waitUntil { harness.transcriber.requests.count == 2 })
        harness.coordinator.cancel(modelContext: harness.context)
        script.hangs = false

        // The stopped job still owns the transcription store, so this start is
        // turned away, but only until that job is gone.
        start(harness)
        #expect(!harness.coordinator.isRunning)
        #expect(await waitUntil { !harness.transcriptions.hasActiveJob })

        start(harness)
        #expect(await waitUntil { harness.coordinator.phase == .completed })
        #expect(harness.coordinator.episodeID == harness.episode.episodeID)
        #expect(!harness.transcriptions.holdsWorkReservation(forEpisodeID: harness.episode.episodeID))
        #expect(harness.transcriber.requests.map(\.engine) == [.whisper, .appleSpeech, .appleSpeech])
    }

    @Test("Improve starts again at once after Stop during the asset install, and the stopped run leaves it alone")
    func improveStartsAgainAfterStopDuringAssetInstall() async throws {
        let provider = FakeAppleSpeechAssetProvider(statusesByLocaleIdentifier: ["en_US": .supported])
        provider.makeInstallGate()
        let harness = try await makeHarness(assetProvider: provider) { request in
            completedStream(for: request)
        }
        start(harness)
        #expect(await waitUntil { provider.installRequests.count == 1 })
        harness.coordinator.cancel(modelContext: harness.context)
        #expect(harness.coordinator.phase == .idle)
        #expect(!harness.transcriptions.holdsWorkReservation(forEpisodeID: harness.episode.episodeID))

        start(harness)
        #expect(harness.coordinator.phase == .installingAssets)
        #expect(harness.transcriptions.holdsWorkReservation(forEpisodeID: harness.episode.episodeID))

        // Lets both runs past the shared install; the stopped one unwinds.
        provider.installGate?.finish()
        #expect(await waitUntil { harness.coordinator.phase == .completed })
        #expect(harness.coordinator.episodeID == harness.episode.episodeID)
        #expect(await waitUntil {
            !harness.transcriptions.holdsWorkReservation(forEpisodeID: harness.episode.episodeID)
        })
        #expect(harness.transcriber.requests.map(\.engine) == [.whisper, .appleSpeech])
    }

    @Test("A failure stays with its episode until an improve of another episode replaces it")
    func improveOfAnotherEpisodeReplacesFailure() async throws {
        let otherEpisode = makeEpisode(episodeID: UUID().uuidString)
        let harness = try await makeHarness { request in
            if request.engine == .whisper {
                completedStream(for: request)
            } else if request.sourceAudioURL == otherEpisode.audioURL {
                hangingStream()
            } else {
                failingStream(message: "Deterministic improve failure")
            }
        }
        let otherFileURL = harness.localFileURL.deletingLastPathComponent()
            .appending(path: "\(otherEpisode.episodeID).mp3")
        try Data("other improvement audio".utf8).write(to: otherFileURL, options: .atomic)
        let otherDownloadRecord = EpisodeDownloadRecord(
            episodeID: otherEpisode.episodeID,
            podcastID: otherEpisode.podcastID,
            sourceAudioURL: otherEpisode.audioURL ?? "",
            localRelativePath: "EpisodeDownloads/\(otherEpisode.episodeID).mp3",
            state: .completed,
            bytesReceived: 10,
            bytesExpected: 10
        )
        harness.context.insert(otherDownloadRecord)
        harness.transcriptions.startTranscription(
            otherEpisode,
            downloadRecord: otherDownloadRecord,
            localFileURL: otherFileURL,
            engine: .whisper,
            modelIdentity: EpisodeTranscriptionModelIdentity(
                modelIdentifier: OpenCastWhisperModel.parakeetV2.rawValue,
                version: OpenCastWhisperModel.parakeetV2.defaultRemoteVersion,
                treeSHA256: String(repeating: "b", count: 64)
            ),
            languageCode: "en",
            modelContext: harness.context
        )
        #expect(await waitUntil {
            harness.transcriptions.record(for: otherEpisode.episodeID)?.state == .completed
                && !harness.transcriptions.hasActiveJob
        })

        start(harness)
        #expect(await waitUntil { harness.coordinator.phase == .failed("Deterministic improve failure") })
        #expect(harness.coordinator.episodeID == harness.episode.episodeID)
        // What the menu asks, for any episode.
        #expect(!harness.coordinator.isRunning)
        #expect(await waitUntil { !harness.transcriptions.hasActiveJob })

        harness.coordinator.start(
            episode: otherEpisode,
            downloadRecord: otherDownloadRecord,
            localFileURL: otherFileURL,
            podcastLanguageCode: nil,
            modelContext: harness.context
        )
        #expect(harness.coordinator.isRunning)
        #expect(harness.coordinator.episodeID == otherEpisode.episodeID)
        #expect(await waitUntil { harness.coordinator.phase == .transcribing })

        harness.coordinator.cancel(modelContext: harness.context)
        #expect(await waitUntil { !harness.transcriptions.hasActiveJob })
    }

    private func start(_ harness: ImprovementHarness) {
        harness.coordinator.start(
            episode: harness.episode,
            downloadRecord: harness.downloadRecord,
            localFileURL: harness.localFileURL,
            podcastLanguageCode: nil,
            modelContext: harness.context
        )
    }

    private typealias ImprovementHarness = (
        context: ModelContext,
        episode: EpisodeListItemSnapshot,
        downloadRecord: EpisodeDownloadRecord,
        localFileURL: URL,
        transcriptions: EpisodeTranscriptionStore,
        transcriber: EpisodeTranscriptionRequestTestTranscriber,
        coordinator: EpisodeTranscriptImprovementCoordinator,
        priorModelIdentifier: String
    )

    /// Builds a completed Whisper transcript, then hands back a coordinator
    /// whose improve attempt streams are test-driven.
    private func makeHarness(
        assetProvider: FakeAppleSpeechAssetProvider = FakeAppleSpeechAssetProvider(),
        improveStream: @escaping @MainActor (EpisodeTranscriptionRunRequest) -> AsyncThrowingStream<EpisodeTranscriptionRunEvent, Error>
    ) async throws -> ImprovementHarness {
        let container = try OpenCastModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "OpenCastImprovementTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let episode = makeEpisode(episodeID: UUID().uuidString)
        let localFileURL = directory.appending(path: "\(episode.episodeID).mp3")
        try Data("deterministic improvement audio".utf8).write(to: localFileURL, options: .atomic)
        let downloadRecord = EpisodeDownloadRecord(
            episodeID: episode.episodeID,
            podcastID: episode.podcastID,
            sourceAudioURL: episode.audioURL ?? "",
            localRelativePath: "EpisodeDownloads/\(episode.episodeID).mp3",
            state: .completed,
            bytesReceived: 10,
            bytesExpected: 10
        )
        context.insert(downloadRecord)
        try context.save()

        let transcriber = EpisodeTranscriptionRequestTestTranscriber { request, attempt in
            attempt == 1
                ? completedStream(for: request)
                : improveStream(request)
        }
        let transcriptions = EpisodeTranscriptionStore(
            transcriber: transcriber,
            fileStore: EpisodeTranscriptFileStore(baseDirectory: directory),
            failureEnvironment: { .foreground }
        )
        transcriptions.startTranscription(
            episode,
            downloadRecord: downloadRecord,
            localFileURL: localFileURL,
            engine: .whisper,
            modelIdentity: EpisodeTranscriptionModelIdentity(
                modelIdentifier: OpenCastWhisperModel.parakeetV2.rawValue,
                version: OpenCastWhisperModel.parakeetV2.defaultRemoteVersion,
                treeSHA256: String(repeating: "b", count: 64)
            ),
            languageCode: "en",
            modelContext: context
        )
        _ = await waitUntil {
            transcriptions.record(for: episode.episodeID)?.state == .completed
                && !transcriptions.hasActiveJob
        }
        guard let priorRecord = transcriptions.record(for: episode.episodeID),
              priorRecord.state == .completed
        else {
            throw ImprovementHarnessError.priorTranscriptNeverCompleted
        }

        let coordinator = EpisodeTranscriptImprovementCoordinator(
            appleSpeechAssets: AppleSpeechAssetStore(provider: assetProvider),
            transcriptions: transcriptions
        )
        return (
            context,
            episode,
            downloadRecord,
            localFileURL,
            transcriptions,
            transcriber,
            coordinator,
            priorRecord.modelIdentifier
        )
    }
}

/// What the improve attempts do, for a test that changes it midway.
@MainActor
private final class ImproveScript {
    var hangs = true
}

private enum ImprovementHarnessError: Error {
    case priorTranscriptNeverCompleted
}

private func makeEpisode(episodeID: String) -> EpisodeListItemSnapshot {
    .fixture(
        episodeID: episodeID,
        title: "Improvement Episode",
        audioURL: "https://example.com/\(episodeID).mp3",
        guid: episodeID
    )
}

@MainActor
private func completedStream(
    for request: EpisodeTranscriptionRunRequest
) -> AsyncThrowingStream<EpisodeTranscriptionRunEvent, Error> {
    AsyncThrowingStream { continuation in
        let segment = OpenCastTranscriptSegment(
            id: 0,
            start: 0,
            end: 2,
            text: "Deterministic transcript",
            avgLogProbability: -0.1,
            noSpeechProbability: 0.01
        )
        continuation.yield(.finished(OpenCastTranscriptionResult(
            modelIdentifier: request.modelIdentifier,
            languageCode: request.languageCode,
            text: segment.text,
            segments: [segment],
            timings: OpenCastTranscriptionTimings(
                audioDuration: 60,
                modelLoading: 0,
                audioLoading: 0,
                transcription: 1,
                fullPipeline: 1,
                realTimeFactor: 0.02,
                decodingFallbackCount: 0,
                decodingFallback: 0,
                decodingWindowCount: 1
            )
        )))
        continuation.finish()
    }
}

private func hangingStream() -> AsyncThrowingStream<EpisodeTranscriptionRunEvent, Error> {
    AsyncThrowingStream { continuation in
        continuation.yield(.progress(EpisodeTranscriptionProgress(
            audioDuration: 60,
            completedDuration: 1,
            checkpointCount: 0,
            currentWindowIndex: 0,
            currentText: nil
        )))
    }
}

private func failingStream(
    message: String
) -> AsyncThrowingStream<EpisodeTranscriptionRunEvent, Error> {
    AsyncThrowingStream { continuation in
        continuation.finish(throwing: NSError(
            domain: "EpisodeTranscriptImprovementCoordinatorTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        ))
    }
}
