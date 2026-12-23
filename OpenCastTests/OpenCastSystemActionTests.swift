import Foundation
import OpenCastCore
import SwiftData
import Testing
@testable import OpenCast

@MainActor
@Suite("System actions")
struct OpenCastSystemActionTests {
    @Test func coldLaunchHydratesOnce() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        try await fixture.model.systemActions.perform(.search("first"), modelContext: fixture.context)
        try await fixture.model.systemActions.perform(.search("second"), modelContext: fixture.context)
        #expect(fixture.model.playbackSurfaceRestorationCount == 1)
        #expect(fixture.model.playback.currentEpisode == nil)
    }

    @Test func deletedIDDoesNotSelectAnotherAmbiguousTitle() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        await #expect(throws: OpenCastSystemActionError.self) {
            try await fixture.model.systemActions.perform(.playEpisode("deleted"), modelContext: fixture.context)
        }
        #expect(fixture.model.playback.currentEpisode == nil)
    }

    @Test func latestUnplayedUsesPublicationOrder() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        try await fixture.model.systemActions.perform(.playLatest(OpenCastSystemActionFixture.feed), modelContext: fixture.context)
        defer { fixture.model.playback.pause() }
        #expect(fixture.model.playback.currentEpisode?.id.rawValue == "episode-2")
        #expect(fixture.model.playback.currentItemSourceIdentity?.assetURL.absoluteString == "https://example.com/2.mp3")
        fixture.model.playback.seek(to: 40)
        fixture.model.playback.pause()
        try await fixture.model.systemActions.perform(.resume, modelContext: fixture.context)
        #expect(fixture.model.playback.position == 40)
    }

    @Test func missingAudioReturnsStructuredFailure() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        await #expect(throws: OpenCastSystemActionError.self) {
            try await fixture.model.systemActions.perform(.playEpisode("episode-0"), modelContext: fixture.context)
        }
    }

    @Test func cancellationDoesNotStartPlayback() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        let task = Task {
            try await fixture.model.systemActions.perform(.playEpisode("episode-1"), modelContext: fixture.context)
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(fixture.model.playback.currentEpisode == nil)
    }

    @Test func catalogLimitsPreserveAmbiguityAndStableIDs() async throws {
        let fixture = try await OpenCastSystemActionFixture.make(episodeCount: 105)
        await fixture.model.ensurePlaybackSurfaceHydrated(modelContext: fixture.context)
        let catalog = try await OpenCastEntityCatalog.make(from: .init(library: fixture.model.library))
        #expect(catalog.shows.map(\.id) == [OpenCastSystemActionFixture.feed])
        #expect(catalog.episodes.count == 100)
        #expect(catalog.episodes.first?.id == "episode-104")
        #expect(catalog.episodes.allSatisfy { $0.title == "Shared Title" })
        #expect(OpenCastIndexRevision(catalog: catalog) == OpenCastIndexRevision(catalog: catalog))
    }

    @Test func catalogOrdersShowsByTitleAndKeepsEachShowsNewestEpisodes() async throws {
        let fixture = try await OpenCastSystemActionFixture.make(episodeCount: 105)
        let library = fixture.model.library
        let otherFeed = "https://example.com/other-actions.xml"
        let otherID = PodcastID(rawValue: otherFeed)
        // Dates interleave with the first show's, and two tie.
        let others = [("other-b", 50.5), ("other-a", 50.5), ("other-new", 200.0)].map { id, published in
            Episode(id: EpisodeID(rawValue: id), podcastID: otherID, podcastTitle: "0 Show", title: id, publishedAt: Date(timeIntervalSince1970: published), duration: 60, audioURL: URL(string: "https://example.com/\(id).mp3"))
        }
        let otherFeedURL = try #require(URL(string: otherFeed))
        try await library.localCache.upsertCache(from: FeedSnapshot(podcast: Podcast(id: otherID, feedURL: otherFeedURL, title: "0 Show"), episodes: others), refreshedAt: .now)
        fixture.context.insert(SubscriptionRecord(feedURL: otherFeed, title: "0 Show"))
        try fixture.context.save()
        await fixture.model.ensurePlaybackSurfaceHydrated(modelContext: fixture.context)

        let catalog = try await OpenCastEntityCatalog.make(from: .init(library: library))

        #expect(catalog.shows.map(\.id) == [otherFeed, OpenCastSystemActionFixture.feed])
        #expect(catalog.episodes.prefix(3).map(\.id) == ["other-new", "other-a", "other-b"])
        #expect(catalog.episodes.prefix(3).allSatisfy { $0.showName == "0 Show" && $0.show?.id == otherFeed })
        let newestFirstIDs = (5..<105).reversed().map { "episode-\($0)" }
        #expect(catalog.episodes.dropFirst(3).map(\.id) == newestFirstIDs)
        #expect(catalog.episodes.dropFirst(3).allSatisfy { $0.showName == "A Show" })
    }

    @Test func cancelledCatalogBuildStops() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        await fixture.model.ensurePlaybackSurfaceHydrated(modelContext: fixture.context)
        let source = OpenCastEntityCatalog.Source(library: fixture.model.library)
        let task = Task { try await OpenCastEntityCatalog.make(from: source) }
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }

    @Test func searchOpensWithBoundedInput() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        try await fixture.model.systemActions.perform(.search(String(repeating: "a", count: 300)), modelContext: fixture.context)
        #expect(fixture.model.systemSearchRequest?.query.count == 256)
        #expect(fixture.model.playback.currentEpisode == nil)
    }

    @Test func unsubscribeRemovesCatalogAndSavedActionAvailability() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        await fixture.model.ensurePlaybackSurfaceHydrated(modelContext: fixture.context)
        await fixture.model.library.unsubscribe(feedURL: OpenCastSystemActionFixture.feed, modelContext: fixture.context)
        let catalog = try await OpenCastEntityCatalog.make(from: .init(library: fixture.model.library))
        #expect(catalog.shows.isEmpty)
        #expect(catalog.episodes.isEmpty)
        await #expect(throws: OpenCastSystemActionError.self) {
            try await fixture.model.systemActions.perform(.playEpisode("episode-1"), modelContext: fixture.context)
        }
    }

    @Test func queryRejectsUnboundedIdentifierRequests() async {
        await #expect(throws: OpenCastSystemActionError.self) {
            _ = try await OpenCastEpisodeQuery().entities(for: Array(repeating: "id", count: 101))
        }
    }

    @Test func downloadedPlaybackResumesPersistedProgress() async throws {
        let directory = URL.temporaryDirectory.appending(path: "intent-download-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileStore = EpisodeDownloadFileStore(baseDirectory: directory)
        let fixture = try await OpenCastSystemActionFixture.make(downloads: DownloadStore(fileStore: fileStore))
        let source = URL(string: "https://example.com/1.mp3")!
        let relativePath = fileStore.relativePath(episodeID: "episode-1", sourceAudioURL: source)
        try fileStore.prepareDownloadsDirectory()
        let file = fileStore.fileURL(relativePath: relativePath)
        _ = try PCM16WAVWriter.write(to: file, durationSeconds: 120) { _ in 0 }
        fixture.context.insert(EpisodeDownloadRecord(episodeID: "episode-1", podcastID: OpenCastSystemActionFixture.feed, sourceAudioURL: source.absoluteString, localRelativePath: relativePath, state: .completed))
        fixture.context.insert(EpisodeProgressRecord(episodeID: "episode-1", podcastID: OpenCastSystemActionFixture.feed, position: 40, duration: 120, updatedAt: .now))
        try fixture.context.save()
        try await fixture.model.systemActions.perform(.playEpisode("episode-1"), modelContext: fixture.context)
        defer { fixture.model.playback.unload() }
        #expect(fixture.model.playback.currentItemSourceIdentity?.assetURL == file)
        // Fresh progress resumes through the tier-1 smart rewind (3 s).
        #expect(fixture.model.playback.position == 37)
    }

    @Test func pauseStopsCurrentPlaybackAndKeepsTheEpisode() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        try await fixture.model.systemActions.perform(.playLatest(OpenCastSystemActionFixture.feed), modelContext: fixture.context)
        defer { fixture.model.playback.pause() }
        #expect(fixture.model.playback.state.showsPauseButton)
        try await fixture.model.systemActions.perform(.pause, modelContext: fixture.context)
        #expect(!fixture.model.playback.state.showsPauseButton)
        #expect(fixture.model.playback.currentEpisode?.id.rawValue == "episode-2")
    }

    @Test func pauseWithNothingLoadedThrowsNothingPlaying() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        await #expect(throws: OpenCastSystemActionError.nothingPlaying) {
            try await fixture.model.systemActions.perform(.pause, modelContext: fixture.context)
        }
    }

    @Test func playPlaylistReplacesQueueAndStartsSilently() async throws {
        let fixture = try await OpenCastSystemActionFixture.make(episodeCount: 4)
        let playlists = try await fixture.seedPlaylists()
        try await fixture.model.systemActions.perform(.playPlaylist(playlists.commuteID), modelContext: fixture.context)
        defer { fixture.model.playback.pause() }
        #expect(fixture.model.playback.currentEpisode?.id.rawValue == "episode-1")
        #expect(fixture.model.upNextQueue.items.map(\.episodeID) == ["episode-2"])
        #expect(fixture.model.upNextQueue.items.map(\.sourcePlaylistID) == [playlists.commuteID])
        #expect(fixture.model.currentPlaylistSourceID == playlists.commuteID)
        // The phone sheet request is posted from a Task after a yield.
        for _ in 0..<10 {
            await Task.yield()
        }
        #expect(fixture.model.nowPlayingPresentationRequest == 0)
    }

    @Test func playPlaylistMissingThrowsUnavailable() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        _ = try await fixture.seedPlaylists()
        await #expect(throws: OpenCastSystemActionError.unavailable) {
            try await fixture.model.systemActions.perform(.playPlaylist("missing-playlist"), modelContext: fixture.context)
        }
        #expect(fixture.model.playback.currentEpisode == nil)
    }

    @Test func playPlaylistEmptyOrAllPlayedThrowsNoUnplayed() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        let playlists = try await fixture.seedPlaylists()
        await #expect(throws: OpenCastSystemActionError.playlistHasNoUnplayedEpisodes) {
            try await fixture.model.systemActions.perform(.playPlaylist(playlists.emptyID), modelContext: fixture.context)
        }
        await #expect(throws: OpenCastSystemActionError.playlistHasNoUnplayedEpisodes) {
            try await fixture.model.systemActions.perform(.playPlaylist(playlists.allPlayedID), modelContext: fixture.context)
        }
        #expect(fixture.model.playback.currentEpisode == nil)
        #expect(fixture.model.upNextQueue.items.isEmpty)
    }

    @Test func playlistQueryRejectsOversizedIdentifierBatch() async {
        await #expect(throws: OpenCastSystemActionError.queryTooLarge) {
            _ = try await OpenCastPlaylistQuery().entities(for: (0..<101).map(String.init))
        }
    }

    @Test func playlistEntitiesSortNewestUpdatedFirstWithInflectedCounts() async throws {
        let fixture = try await OpenCastSystemActionFixture.make()
        let playlists = try await fixture.seedPlaylists()
        await fixture.model.ensurePlaybackSurfaceHydrated(modelContext: fixture.context)
        let model = fixture.model
        // The store follows the collection's sort preference; the entities must not.
        model.playlists.sortOrder = .name
        #expect(model.playlists.playlists.map(\.playlistID).first == playlists.allPlayedID)

        let entities = OpenCastPlaylistEntity.entities(for: model.playlists.playlists) { model.playlistEpisodeCount(for: $0) }

        #expect(entities.map(\.id) == [playlists.commuteID, playlists.allPlayedID, playlists.emptyID, playlists.smartID])
        #expect(entities.prefix(3).map(\.episodeCountText) == ["2 episodes", "1 episode", "No episodes"])
        #expect(entities.prefix(3).map(\.episodeCount) == [2, 1, 0])
        #expect(entities.first?.title == "Commute")
    }

    @Test func playPlaylistQueueFailureAfterStartIsAQueueError() async throws {
        let queue = UpNextQueueStore { _ in throw CocoaError(.fileWriteOutOfSpace) }
        let fixture = try await OpenCastSystemActionFixture.make(queue: queue)
        let playlists = try await fixture.seedPlaylists()
        await #expect(throws: OpenCastSystemActionError.queueFailed) {
            try await fixture.model.systemActions.perform(.playPlaylist(playlists.commuteID), modelContext: fixture.context)
        }
        defer { fixture.model.playback.pause() }
        #expect(fixture.model.playback.currentEpisode?.id.rawValue == "episode-1")
        #expect(fixture.model.upNextQueue.items.isEmpty)
    }
}

/// Fails the library's synced-store saves once switched on, so loading can
/// finish before a write is made to fail.
private final class SwitchableSaveFailure {
    var failsSaves = false

    func save(_ context: ModelContext) throws {
        if failsSaves {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        try context.save()
    }
}
