import Foundation
import Observation
import OpenCastCore
import SwiftData

/// The synced progress table's writer and published projection: every
/// progress save (through the self-save ledger), the store-ordered record
/// array with its latest-per-episode index, and the revision that rows
/// observe for index membership changes. Store-level presentation — the
/// failed state and the error banner — stays with LibraryStore: every
/// method here throws and the store records the failure.
@Observable
final class EpisodeProgressWriter {
    /// Moves only on index membership changes and reloads; rows observe their SwiftData model.
    private(set) var revision = 0
    /// Moves on any write that can change a played-state filter's input, in-place edits included,
    /// but not on a position-only flush, so listening does not re-evaluate every list. A failed
    /// save still moves it: the live row keeps the edit.
    private(set) var statusRevision = 0
    /// Set by a suppressed save that changed a status; drained into
    /// `statusRevision` when suppression ends.
    @ObservationIgnored private var hasPendingStatusChange = false
    @ObservationIgnored private var index = EpisodeProgressIndex()
    @ObservationIgnored private let ledger: SyncedStoreSelfSaveLedger
    @ObservationIgnored let importMonitor = SyncedStoreImportMonitor()
    /// The table as of the last probed reload, moved along by this writer's own saves.
    @ObservationIgnored private var lastProbe: StoreProbe?
    @ObservationIgnored private var lastReloadedImportCount = 0

    /// Misses an edit stamped older than the newest row, so a finished import bypasses it.
    private struct StoreProbe: Equatable {
        var count: Int
        var latestUpdatedAt: Date?
    }

    init(ledger: SyncedStoreSelfSaveLedger) {
        self.ledger = ledger
    }

    var records: [EpisodeProgressRecord] {
        index.records
    }

    /// Reads the tracked revision before the ignored index so a body whose
    /// lookup missed still invalidates once the record appears.
    func latestRecord(for episodeID: String) -> EpisodeProgressRecord? {
        _ = revision
        return index.latest(for: episodeID)
    }

    // MARK: - Projection

    func reload(modelContext: ModelContext) throws {
        replaceAll(try modelContext.fetch(EpisodeProgressIndex.allRecordsDescriptor()))
        publishStatusChange(false)
    }

    /// Refetches and republishes only when the stored rows differ from the
    /// projection; returns whether they did.
    @discardableResult
    func reloadIfChanged(modelContext: ModelContext) throws -> Bool {
        let fetchedRecords = try modelContext.fetch(EpisodeProgressIndex.allRecordsDescriptor())
        publishStatusChange(false)
        guard !EpisodeProgressIndex.records(index.records, match: fetchedRecords) else {
            return false
        }
        replaceAll(fetchedRecords)
        return true
    }

    /// `reloadIfChanged` behind the cheap probe; nil when nothing moved and no refetch ran.
    func reloadIfStoreMoved(modelContext: ModelContext) throws -> Bool? {
        // Read before the fetches: an import that finishes during them keeps its signal.
        let importCount = importMonitor.finishedImportCount
        let probe = try storeProbe(modelContext: modelContext)
        guard probe != lastProbe
            || importCount != lastReloadedImportCount
            || hasPendingStatusChange
        else {
            return nil
        }
        let didChange = try reloadIfChanged(modelContext: modelContext)
        lastProbe = probe
        lastReloadedImportCount = importCount
        return didChange
    }

    func replaceAll(_ records: [EpisodeProgressRecord]) {
        if index.replaceAll(records) {
            revision &+= 1
        }
    }

    func reset() {
        index = EpisodeProgressIndex()
        hasPendingStatusChange = false
        lastProbe = nil
        revision &+= 1
    }

    // MARK: - Writes

    /// Returns false, without saving, when nothing meaningful changed. With
    /// `refreshObservableProgress: false` the projection waits for the next `reloadIfChanged`.
    func update(
        episodeID: String,
        podcastID: String,
        position: TimeInterval,
        duration: TimeInterval?,
        isPlayed: Bool,
        modelContext: ModelContext,
        refreshObservableProgress: Bool
    ) throws -> Bool {
        let updatedRecord: EpisodeProgressRecord
        let changesStatus: Bool
        let probeBeforeSave: StoreProbe?
        var insertedCount = 0
        if let existing = try latestStoredRecord(
            episodeID: episodeID,
            podcastID: podcastID,
            modelContext: modelContext
        ) {
            guard EpisodeProgressRules.hasMeaningfulProgressChange(
                existing,
                position: position,
                duration: duration,
                isPlayed: isPlayed
            ) else {
                return false
            }

            changesStatus = Self.changesStatus(
                existing,
                position: position,
                duration: duration,
                isPlayed: isPlayed
            )
            probeBeforeSave = probeIfUnmoved(modelContext: modelContext)
            existing.position = position
            existing.duration = duration
            existing.isPlayed = isPlayed
            existing.updatedAt = .now
            updatedRecord = existing
        } else {
            let record = EpisodeProgressRecord(
                episodeID: episodeID,
                podcastID: podcastID,
                position: position,
                duration: duration,
                isPlayed: isPlayed
            )
            probeBeforeSave = probeIfUnmoved(modelContext: modelContext)
            modelContext.insert(record)
            insertedCount = 1
            updatedRecord = record
            changesStatus = true
        }

        defer {
            if refreshObservableProgress {
                publishStatusChange(changesStatus)
            } else if changesStatus {
                hasPendingStatusChange = true
            }
        }
        try ledger.save(modelContext)
        if refreshObservableProgress, index.apply(updatedRecord) {
            revision &+= 1
        }
        if let probeBeforeSave {
            absorbOwnSave(of: updatedRecord, insertedCount: insertedCount, into: probeBeforeSave)
        }
        return true
    }

    /// Marks every listed episode played in one save; returns false when
    /// each record already carried that state.
    func markAllPlayed(
        _ episodes: [EpisodeListItemSnapshot],
        podcastID: String,
        modelContext: ModelContext
    ) throws -> Bool {
        let targetPodcastID = podcastID
        let storedRecords = try modelContext.fetch(
            FetchDescriptor<EpisodeProgressRecord>(
                predicate: #Predicate { record in
                    record.podcastID == targetPodcastID
                }
            )
        )
        let latestRecordByEpisodeID = EpisodeProgressIndex.latestRecordsByEpisodeID(storedRecords)

        let updatedAt = Date.now
        var hasChanges = false
        for episode in episodes {
            let duration = sanitizedDuration(episode.duration)
            let position = duration ?? 0
            if let record = latestRecordByEpisodeID[episode.episodeID] {
                guard EpisodeProgressRules.hasMeaningfulProgressChange(
                    record,
                    position: position,
                    duration: duration,
                    isPlayed: true
                ) else {
                    continue
                }
                record.position = position
                record.duration = duration
                record.isPlayed = true
                record.updatedAt = updatedAt
            } else {
                modelContext.insert(
                    EpisodeProgressRecord(
                        episodeID: episode.episodeID,
                        podcastID: podcastID,
                        position: position,
                        duration: duration,
                        isPlayed: true,
                        updatedAt: updatedAt
                    )
                )
            }
            hasChanges = true
        }

        guard hasChanges else {
            return false
        }

        defer { publishStatusChange() }
        try ledger.save(modelContext)
        try reload(modelContext: modelContext)
        return true
    }

    /// An archived subscription still marks its show as kept.
    func deleteUnsubscribedRecords(
        modelContext: ModelContext,
        writingTombstonesAt tombstoneDate: Date?,
        matching isPrunable: (EpisodeProgressRecord) -> Bool
    ) throws -> Int {
        let subscribedFeedURLs = Set(
            try modelContext.fetch(FetchDescriptor<SubscriptionRecord>()).map(\.feedURL)
        )
        let prunableRecords = try modelContext.fetch(EpisodeProgressIndex.allRecordsDescriptor())
            .filter { record in
                !subscribedFeedURLs.contains(record.podcastID) && isPrunable(record)
            }
        guard !prunableRecords.isEmpty else {
            return 0
        }

        for record in prunableRecords {
            modelContext.delete(record)
        }

        if let tombstoneDate {
            let clearedFeedURLs = Set(
                prunableRecords.map { URLCanonicalizer.canonicalString(forRawString: $0.podcastID) }
            )
            for feedURL in clearedFeedURLs {
                modelContext.insert(
                    SyncTombstoneRecord(scope: .feedProgress, feedURL: feedURL, deletedAt: tombstoneDate)
                )
            }
        }

        defer { publishStatusChange() }
        try ledger.save(modelContext)
        try reloadIfChanged(modelContext: modelContext)
        return prunableRecords.count
    }

    /// Deletes one episode's progress rows and tombstones the episode;
    /// returns false when there was nothing to clear.
    func clear(episodeID: String, podcastID: String, modelContext: ModelContext) throws -> Bool {
        let records = try storedRecords(episodeID: episodeID, podcastID: podcastID, modelContext: modelContext)
        guard !records.isEmpty else {
            return false
        }

        for record in records {
            modelContext.delete(record)
        }
        modelContext.insert(
            SyncTombstoneRecord(
                scope: .episodeProgress,
                feedURL: URLCanonicalizer.canonicalString(forRawString: podcastID),
                episodeID: episodeID
            )
        )

        defer { publishStatusChange() }
        try ledger.save(modelContext)
        try reloadIfChanged(modelContext: modelContext)
        return true
    }

    /// Nil when the store has moved since the last probed reload, which then still has to run.
    /// Taken before the edit: fetches see the context's unsaved changes.
    private func probeIfUnmoved(modelContext: ModelContext) -> StoreProbe? {
        guard let lastProbe, let probe = try? storeProbe(modelContext: modelContext), probe == lastProbe else {
            return nil
        }
        return probe
    }

    /// Derived rather than probed again, so a remote row that lands during the save still differs
    /// from it. A suppressed write the projection does not hold yet is left for the next reload,
    /// as is one stamped older than the newest row.
    private func absorbOwnSave(of record: EpisodeProgressRecord, insertedCount: Int, into probe: StoreProbe) {
        guard index.latest(for: record.episodeID) === record,
              record.updatedAt >= probe.latestUpdatedAt ?? .distantPast
        else {
            return
        }
        lastProbe = StoreProbe(count: probe.count + insertedCount, latestUpdatedAt: record.updatedAt)
    }

    private func publishStatusChange(_ changesStatus: Bool = true) {
        guard changesStatus || hasPendingStatusChange else {
            return
        }
        hasPendingStatusChange = false
        statusRevision &+= 1
    }

    private static func changesStatus(
        _ existing: EpisodeProgressRecord,
        position: TimeInterval,
        duration: TimeInterval?,
        isPlayed: Bool
    ) -> Bool {
        guard let previous = statusInputs(
            position: existing.position,
            duration: existing.duration,
            isPlayed: existing.isPlayed
        ),
            let updated = statusInputs(position: position, duration: duration, isPlayed: isPlayed)
        else {
            return true
        }
        return previous != updated
    }

    /// Must match what `LibraryStore.progressSummary` feeds the played-state filters. Nil without
    /// a duration: the summary then uses the episode's own, which this writer cannot see.
    private static func statusInputs(
        position: TimeInterval,
        duration: TimeInterval?,
        isPlayed: Bool
    ) -> (isCompleted: Bool, hasPosition: Bool)? {
        guard let duration else {
            return nil
        }
        let validDuration = sanitizedDuration(duration)
        let validPosition = sanitizedPosition(position, duration: validDuration)
        return (
            isCompleted: isPlayed || EpisodeProgressRules.isPlayed(position: validPosition, duration: validDuration),
            hasPosition: validPosition >= 1
        )
    }

    // MARK: - Fetches

    private func storeProbe(modelContext: ModelContext) throws -> StoreProbe {
        let count = try modelContext.fetchCount(FetchDescriptor<EpisodeProgressRecord>())
        var latestDescriptor = FetchDescriptor<EpisodeProgressRecord>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        latestDescriptor.fetchLimit = 1
        let latestUpdatedAt = try modelContext.fetch(latestDescriptor).first?.updatedAt
        return StoreProbe(count: count, latestUpdatedAt: latestUpdatedAt)
    }

    private func latestStoredRecord(
        episodeID: String,
        podcastID: String,
        modelContext: ModelContext
    ) throws -> EpisodeProgressRecord? {
        var descriptor = Self.recordsDescriptor(episodeID: episodeID, podcastID: podcastID)
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func storedRecords(
        episodeID: String,
        podcastID: String,
        modelContext: ModelContext
    ) throws -> [EpisodeProgressRecord] {
        try modelContext.fetch(Self.recordsDescriptor(episodeID: episodeID, podcastID: podcastID))
    }

    private static func recordsDescriptor(
        episodeID: String,
        podcastID: String
    ) -> FetchDescriptor<EpisodeProgressRecord> {
        FetchDescriptor<EpisodeProgressRecord>(
            predicate: #Predicate { record in
                record.episodeID == episodeID && record.podcastID == podcastID
            },
            sortBy: [
                SortDescriptor(\.updatedAt, order: .reverse),
                SortDescriptor(\.position, order: .reverse),
                SortDescriptor(\.duration, order: .reverse)
            ]
        )
    }
}
