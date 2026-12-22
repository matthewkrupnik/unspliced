import Foundation
import OpenCastCore
import SwiftData
import Testing
@testable import OpenCast

@MainActor
@Suite("Playback progress persistence")
struct PlaybackProgressPersistenceTests {
    @Test("Progress persists from a scene-independent owner")
    func persistsProgressWithoutAScene() async throws {
        let container = try OpenCastModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let appModel = OpenCastAppModel(
            localLibraryCacheStore: SQLiteLocalLibraryCacheStore.inMemory(),
            allowsAutomaticFeedRefresh: false
        )
        let episode = Episode(
            id: EpisodeID(rawValue: "persistence-episode"),
            podcastID: PodcastID(rawValue: "https://example.com/feed.xml"),
            podcastTitle: "Example Show",
            title: "Example Episode",
            duration: 600,
            audioURL: URL(string: "https://example.com/persistence-episode.mp3")
        )

        appModel.startPlaybackProgressPersistence(modelContext: context)
        try appModel.playback.load(episode, startPosition: 42)
        appModel.playback.pause()

        #expect(
            await waitUntil {
                (try? context.fetch(FetchDescriptor<EpisodeProgressRecord>()))?
                    .first { $0.episodeID == episode.id.rawValue }?
                    .position == 42
            }
        )
    }

    @Test("Flushing an unchanged episode saves nothing and bumps no updatedAt")
    func flushWithUnchangedEpisodeIsNoOp() async throws {
        let container = try OpenCastModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let appModel = OpenCastAppModel(
            localLibraryCacheStore: SQLiteLocalLibraryCacheStore.inMemory(),
            allowsAutomaticFeedRefresh: false
        )
        let episode = Episode(
            id: EpisodeID(rawValue: "no-op-flush-episode"),
            podcastID: PodcastID(rawValue: "https://example.com/feed.xml"),
            podcastTitle: "Example Show",
            title: "Example Episode",
            duration: 600,
            audioURL: URL(string: "https://example.com/no-op-flush-episode.mp3")
        )

        try appModel.playback.load(episode, startPosition: 42)
        appModel.playback.pause()
        appModel.flushPlaybackProgress(modelContext: context)

        let preferenceKey = "playback.lastEpisodeID"
        let preferences = try context.fetch(FetchDescriptor<LocalPreferenceRecord>())
            .filter { $0.key == preferenceKey }
        let record = try #require(preferences.first)
        #expect(record.value == episode.id.rawValue)
        let updatedAtAfterFirstFlush = record.updatedAt
        let selfSaveCountAfterFirstFlush = appModel.library.syncedStoreSelfSaveCount

        try await Task.sleep(for: .milliseconds(20))
        appModel.flushPlaybackProgress(modelContext: context)

        #expect(record.updatedAt == updatedAtAfterFirstFlush)
        #expect(appModel.library.syncedStoreSelfSaveCount == selfSaveCountAfterFirstFlush)
        let preferencesAfterSecondFlush = try context.fetch(FetchDescriptor<LocalPreferenceRecord>())
            .filter { $0.key == preferenceKey }
        #expect(preferencesAfterSecondFlush.count == preferences.count)
    }

    @Test("A paused, unmoved episode never overwrites newer synced progress", arguments: [false, true])
    func pausedFlushKeepsSyncedProgress(isPlayedElsewhere: Bool) throws {
        let (appModel, context) = try makeFixture()
        try appModel.playback.load(makeEpisode("paused-episode"), startPosition: 42)
        appModel.playback.pause()
        #expect(appModel.flushPlaybackProgress(modelContext: context))

        let record = try syncProgress(of: "paused-episode", to: 400, isPlayed: isPlayedElsewhere, in: context)
        let syncedAt = record.updatedAt

        #expect(!appModel.flushPlaybackProgress(modelContext: context))
        #expect(record.position == 400)
        #expect(record.isPlayed == isPlayedElsewhere)
        #expect(record.updatedAt == syncedAt)

        // Moving while paused is the listener's own progress again.
        appModel.playback.skip(by: 30)
        #expect(appModel.flushPlaybackProgress(modelContext: context))
        #expect(record.position == 72)
        #expect(!record.isPlayed)
        appModel.playback.unload()
    }

    @Test("A paused flush that found the row already current also counts as saved")
    func unchangedFlushKeepsSyncedProgress() throws {
        let (appModel, context) = try makeFixture()
        context.insert(
            EpisodeProgressRecord(
                episodeID: "current-episode",
                podcastID: "https://example.com/feed.xml",
                position: 42,
                duration: 600,
                isPlayed: false
            )
        )
        try context.save()
        try appModel.playback.load(makeEpisode("current-episode"), startPosition: 42)
        #expect(!appModel.flushPlaybackProgress(modelContext: context))

        let record = try syncProgress(of: "current-episode", to: 400, in: context)

        #expect(!appModel.flushPlaybackProgress(modelContext: context))
        #expect(record.position == 400)
        appModel.playback.unload()
    }

    @Test("A failed save is retried by the next flush of the same position")
    func failedSaveIsNotRememberedAsSaved() throws {
        var failsSaves = false
        let (appModel, context) = try makeFixture { context in
            if failsSaves {
                throw ProgressSaveFailure()
            }
            try context.save()
        }
        try appModel.playback.load(makeEpisode("failed-save-episode"), startPosition: 42)
        #expect(appModel.flushPlaybackProgress(modelContext: context))

        appModel.playback.seek(to: 100)
        failsSaves = true
        #expect(!appModel.flushPlaybackProgress(modelContext: context))
        failsSaves = false
        // The edit that never reached the store is lost.
        let record = try syncProgress(of: "failed-save-episode", to: 42, in: context)

        #expect(appModel.flushPlaybackProgress(modelContext: context))
        #expect(record.position == 100)
        appModel.playback.unload()
    }

    @Test("Another episode at the same position saves its own progress")
    func savedPositionIsKeyedByEpisode() throws {
        let (appModel, context) = try makeFixture()
        try appModel.playback.load(makeEpisode("episode-a"), startPosition: 42)
        #expect(appModel.flushPlaybackProgress(modelContext: context))

        try appModel.playback.load(makeEpisode("episode-b"), startPosition: 42)

        #expect(appModel.flushPlaybackProgress(modelContext: context))
        appModel.playback.unload()
    }

    @Test("Finishing saves even within a second of the last saved position")
    func finishAlwaysSaves() throws {
        let (appModel, context) = try makeFixture()
        let episode = makeEpisode("finished-episode")
        try appModel.playback.load(episode, startPosition: 599.5)
        #expect(appModel.flushPlaybackProgress(modelContext: context))
        let record = try syncProgress(of: "finished-episode", to: 100, in: context)

        appModel.handlePlaybackEpisodeFinished(episode, policy: .stop, modelContext: context)

        #expect(record.isPlayed)
        #expect(appModel.playback.currentEpisode == nil)
    }

    @Test("Marking the loaded episode unplayed saves its return to the start")
    func clearingLoadedEpisodeSavesStart() throws {
        let (appModel, context) = try makeFixture()
        let episode = makeEpisode("cleared-episode")
        try appModel.playback.load(episode, startPosition: 42)
        #expect(appModel.flushPlaybackProgress(modelContext: context))
        try syncProgress(of: "cleared-episode", to: 600, isPlayed: true, in: context)

        #expect(appModel.clearEpisodeProgress(EpisodeListItemSnapshot(episode: episode), modelContext: context))
        #expect(appModel.flushPlaybackProgress(modelContext: context))

        let records = try context.fetch(FetchDescriptor<EpisodeProgressRecord>())
        #expect(records.map(\.position) == [0])
        #expect(records.map(\.isPlayed) == [false])
        appModel.playback.unload()
    }

    @Test("Periodic synced flush runs on a minute cadence")
    func periodicFlushRunsOnMinuteCadence() {
        #expect(OpenCastAppModel.playbackProgressPersistenceInterval == .seconds(60))
    }

    @Test("A seek boundary flushes immediately regardless of tick phase")
    func seekBoundaryFlushesImmediately() async throws {
        let container = try OpenCastModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let appModel = OpenCastAppModel(
            localLibraryCacheStore: SQLiteLocalLibraryCacheStore.inMemory(),
            allowsAutomaticFeedRefresh: false
        )
        let episode = Episode(
            id: EpisodeID(rawValue: "seek-boundary-episode"),
            podcastID: PodcastID(rawValue: "https://example.com/feed.xml"),
            podcastTitle: "Example Show",
            title: "Example Episode",
            duration: 600,
            audioURL: URL(string: "https://example.com/seek-boundary-episode.mp3")
        )

        appModel.startPlaybackProgressPersistence(modelContext: context)
        try appModel.playback.load(episode, startPosition: 42)
        appModel.playback.seek(to: 100)

        // The wait ceiling is half the periodic interval, so only the
        // boundary flush can satisfy it.
        #expect(
            await waitUntil {
                (try? context.fetch(FetchDescriptor<EpisodeProgressRecord>()))?
                    .first { $0.episodeID == episode.id.rawValue }?
                    .position == 100
            }
        )
    }

    private func makeFixture(
        save: @escaping (ModelContext) throws -> Void = { try $0.save() }
    ) throws -> (appModel: OpenCastAppModel, context: ModelContext) {
        let context = ModelContext(try OpenCastModelContainerFactory.make(inMemory: true))
        let appModel = OpenCastAppModel(
            library: LibraryStore(
                localCache: SQLiteLocalLibraryCacheStore.inMemory(),
                savePlaybackSkipSettingsModelContext: save
            ),
            allowsAutomaticFeedRefresh: false
        )
        return (appModel, context)
    }

    private func makeEpisode(_ id: String) -> Episode {
        Episode(
            id: EpisodeID(rawValue: id),
            podcastID: PodcastID(rawValue: "https://example.com/feed.xml"),
            podcastTitle: "Example Show",
            title: "Example Episode",
            duration: 600,
            audioURL: URL(string: "https://example.com/\(id).mp3")
        )
    }

    /// Writes the episode's row the way an import from another device leaves it.
    @discardableResult
    private func syncProgress(
        of episodeID: String,
        to position: TimeInterval,
        isPlayed: Bool = false,
        in context: ModelContext
    ) throws -> EpisodeProgressRecord {
        let record = try #require(
            try context.fetch(FetchDescriptor<EpisodeProgressRecord>()).first { $0.episodeID == episodeID }
        )
        record.position = position
        record.isPlayed = isPlayed
        record.updatedAt = .now
        try context.save()
        return record
    }

    /// Deliberately shorter than the shared helper: these waits mean "sooner
    /// than the 60-second periodic flush", so the ceiling is half of it.
    private func waitUntil(_ condition: @escaping @MainActor () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(30)
        while ContinuousClock.now < deadline {
            if condition() {
                return true
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return condition()
    }
}

private struct ProgressSaveFailure: Error {}
