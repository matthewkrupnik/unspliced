import Foundation
import OpenCastCore
import SwiftData
import Testing
@testable import OpenCast

@MainActor
@Suite("Library progress writes")
struct LibraryProgressWriteTests {
    /// Background playback flushes skip the observable refresh so a
    /// non-visible scene never invalidates rows; the row must still be saved
    /// and credited, and the next progress refetch publishes it.
    @Test("A write that skips the observable refresh stays invisible until the next progress refetch")
    func unobservedWriteStaysInvisibleUntilRefetch() async throws {
        let container = try OpenCastModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let store = LibraryStore(localCache: SQLiteLocalLibraryCacheStore.inMemory())
        let episodeID = "unobserved-episode"
        let podcastID = "https://example.com/unobserved.xml"
        await store.load(modelContext: context)

        #expect(store.updateProgress(
            episodeID: episodeID,
            podcastID: podcastID,
            position: 30,
            duration: 120,
            modelContext: context,
            refreshObservableProgress: false
        ))

        #expect(try context.fetch(FetchDescriptor<EpisodeProgressRecord>()).count == 1)
        #expect(store.syncedStoreSelfSaveCount == 1)
        #expect(store.progressRecord(for: episodeID) == nil)
        #expect(store.progressRecords.isEmpty)

        store.refreshProgressRecords(modelContext: context)

        #expect(store.progressRecord(for: episodeID)?.position == 30)
        #expect(store.progressRecords.map(\.episodeID) == [episodeID])
        #expect(store.syncedStoreSelfSaveCount == 1)
        #expect(store.lastErrorMessage == nil)
    }

    /// Smart playlists key their evaluations on `progressChangeRevision`.
    /// A status change saved while the observable refresh is suppressed (a
    /// boundary flush with Now Playing presented) must reach that token once
    /// suppression ends, even though the next observable write only sees the
    /// already-updated row.
    @Test("A suppressed status change reaches the progress change token with the next observable write")
    func suppressedStatusChangeReachesProgressChangeToken() async throws {
        let container = try OpenCastModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let store = LibraryStore(localCache: SQLiteLocalLibraryCacheStore.inMemory())
        let episodeID = "suppressed-status-episode"
        let podcastID = "https://example.com/suppressed-status.xml"
        await store.load(modelContext: context)
        store.updateProgress(
            episodeID: episodeID,
            podcastID: podcastID,
            position: 0,
            duration: 600,
            modelContext: context
        )
        let published = store.progressChangeRevision

        store.updateProgress(
            episodeID: episodeID,
            podcastID: podcastID,
            position: 10,
            duration: 600,
            modelContext: context,
            refreshObservableProgress: false
        )
        #expect(store.progressChangeRevision == published)

        store.updateProgress(
            episodeID: episodeID,
            podcastID: podcastID,
            position: 20,
            duration: 600,
            modelContext: context
        )
        #expect(store.progressChangeRevision != published)
        #expect(store.progressRecord(for: episodeID)?.position == 20)
        #expect(store.lastErrorMessage == nil)
    }

    @Test("An observable write publishes the record immediately")
    func observableWritePublishesImmediately() async throws {
        let container = try OpenCastModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let store = LibraryStore(localCache: SQLiteLocalLibraryCacheStore.inMemory())
        let episodeID = "observed-episode"
        let podcastID = "https://example.com/observed.xml"
        await store.load(modelContext: context)

        #expect(store.updateProgress(
            episodeID: episodeID,
            podcastID: podcastID,
            position: 45,
            duration: 120,
            modelContext: context
        ))

        #expect(store.progressRecord(for: episodeID)?.position == 45)
        #expect(store.progressRecords.map(\.episodeID) == [episodeID])
        #expect(store.syncedStoreSelfSaveCount == 1)
    }
    @Test("The app's own progress saves cause no refetch on the next tick or activation")
    func ownProgressSavesCauseNoRefetch() async throws {
        let (store, context) = try await makeStoreWithSettledProbe()
        let refetches = store.progressRefetchRevision
        let skips = store.syncedProgressProbeSkipCount

        #expect(save(store, position: 90, modelContext: context))
        #expect(try !store.reloadSyncedUserData(modelContext: context).progressRecordsChanged)
        // Saved behind Now Playing, onto a row the store already publishes.
        #expect(save(store, position: 150, modelContext: context, refreshObservableProgress: false))
        _ = try store.reloadSyncedUserData(modelContext: context)
        // The first save for another episode.
        #expect(save(store, episodeID: "second-episode", position: 20, modelContext: context))
        _ = try store.reloadSyncedUserData(modelContext: context)
        store.refreshProgressRecords(modelContext: context)

        #expect(store.syncedProgressProbeSkipCount == skips + 3)
        #expect(store.progressRefetchRevision == refetches)
        #expect(store.progressRecord(for: Self.episodeID)?.position == 150)
        #expect(store.progressRecord(for: "second-episode")?.position == 20)
    }

    @Test("A remote row that landed before an own save is still picked up")
    func remoteRowBeforeOwnSaveIsPickedUp() async throws {
        let (store, context) = try await makeStoreWithSettledProbe()
        context.insert(remoteRecord())
        try context.save()

        #expect(save(store, position: 90, modelContext: context))
        let result = try store.reloadSyncedUserData(modelContext: context)

        #expect(result.progressRecordsChanged)
        #expect(store.progressRecord(for: "remote-episode")?.position == 40)
    }

    @Test("A remote row that lands during an own save is still picked up")
    func remoteRowDuringOwnSaveIsPickedUp() async throws {
        var rowLandingWithNextSave: EpisodeProgressRecord?
        let (store, context) = try await makeStoreWithSettledProbe { modelContext in
            if let row = rowLandingWithNextSave {
                rowLandingWithNextSave = nil
                modelContext.insert(row)
            }
            try modelContext.save()
        }
        rowLandingWithNextSave = remoteRecord()

        #expect(save(store, position: 90, modelContext: context))
        #expect(rowLandingWithNextSave == nil)
        store.refreshProgressRecords(modelContext: context)

        #expect(store.progressRecord(for: "remote-episode")?.position == 40)
    }

    @Test("A new row saved without the observable refresh still publishes on activation")
    func suppressedNewRowPublishesOnActivation() async throws {
        let (store, context) = try await makeStoreWithSettledProbe()

        #expect(save(
            store,
            episodeID: "suppressed-episode",
            position: 30,
            modelContext: context,
            refreshObservableProgress: false
        ))
        #expect(store.progressRecord(for: "suppressed-episode") == nil)
        store.refreshProgressRecords(modelContext: context)

        #expect(store.progressRecord(for: "suppressed-episode")?.position == 30)
    }

    /// The 60-second poll goes through `reloadSyncedUserData`, activation through
    /// `refreshProgressRecords`.
    @Test("A remote edit older than the newest row reaches the next poll and the next activation", arguments: [true, false])
    func olderRemoteEditIsPickedUpAfterImport(polls: Bool) async throws {
        let (store, context) = try await makeStoreWithSettledProbe()
        context.insert(remoteRecord())
        try context.save()
        _ = try store.reloadSyncedUserData(modelContext: context)
        #expect(store.progressRecord(for: "remote-episode")?.position == 40)
        let refetches = store.progressRefetchRevision

        // Neither the row count nor the newest stamp moves.
        let importContext = ModelContext(context.container)
        let imported = try #require(
            try importContext.fetch(FetchDescriptor<EpisodeProgressRecord>())
                .first { $0.episodeID == "remote-episode" }
        )
        imported.position = 200
        imported.updatedAt = Date(timeIntervalSince1970: 1_700_000_100)
        try importContext.save()
        store.progressWriter.importMonitor.importFinished()

        if polls {
            _ = try store.reloadSyncedUserData(modelContext: context)
        } else {
            store.refreshProgressRecords(modelContext: context)
        }

        #expect(store.progressRefetchRevision == refetches + 1)
        #expect(store.progressRecord(for: "remote-episode")?.position == 200)
    }

    // MARK: - Helpers

    private static let episodeID = "playing-episode"
    private static let podcastID = "https://example.com/playing.xml"

    /// One published row, and a probe that matches the store.
    private func makeStoreWithSettledProbe(
        performSave: @escaping (ModelContext) throws -> Void = { try $0.save() }
    ) async throws -> (LibraryStore, ModelContext) {
        let container = try OpenCastModelContainerFactory.make(inMemory: true)
        let context = ModelContext(container)
        let store = LibraryStore(
            localCache: SQLiteLocalLibraryCacheStore.inMemory(),
            savePlaybackSkipSettingsModelContext: performSave
        )
        await store.load(modelContext: context)
        #expect(save(store, position: 30, modelContext: context))
        _ = try store.reloadSyncedUserData(modelContext: context)
        return (store, context)
    }

    private func save(
        _ store: LibraryStore,
        episodeID: String = Self.episodeID,
        position: TimeInterval,
        modelContext: ModelContext,
        refreshObservableProgress: Bool = true
    ) -> Bool {
        store.updateProgress(
            episodeID: episodeID,
            podcastID: Self.podcastID,
            position: position,
            duration: 600,
            modelContext: modelContext,
            refreshObservableProgress: refreshObservableProgress
        )
    }

    /// Stamped older than the playing row, so only the row count gives it away.
    private func remoteRecord() -> EpisodeProgressRecord {
        EpisodeProgressRecord(
            episodeID: "remote-episode",
            podcastID: Self.podcastID,
            position: 40,
            duration: 600,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }
}
