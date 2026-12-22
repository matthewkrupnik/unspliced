import Foundation
import OpenCastCore
import SwiftData

/// Never saves: the tombstones must land in the caller's save with the records they cover.
enum EpisodeIdentityMigrationApplier {
    static func apply(
        _ matches: [EpisodeIdentityReconciler.Match],
        canonicalFeedURL: String,
        sidecarMigrators: [any EpisodeIdentitySidecarMigrating],
        modelContext: ModelContext
    ) throws {
        let deletedAt = Date.now
        var progressTombstones = SyncDuplicateRepairer.TombstoneIndex(
            try modelContext.fetch(FetchDescriptor<SyncTombstoneRecord>())
        )
        for match in matches {
            try migrateNotes(
                from: match.departedEpisodeID,
                to: match.successorEpisodeID,
                canonicalFeedURL: canonicalFeedURL,
                modelContext: modelContext
            )
            try migrateProgressRecords(
                from: match.departedEpisodeID,
                to: match.successorEpisodeID,
                canonicalFeedURL: canonicalFeedURL,
                tombstones: progressTombstones,
                modelContext: modelContext
            )
            for migrator in sidecarMigrators {
                try migrator.migrateEpisodeSidecars(
                    from: match.departedEpisodeID,
                    to: match.successorEpisodeID,
                    canonicalPodcastID: canonicalFeedURL,
                    modelContext: modelContext
                )
            }
            try migrateAdFreePassQueueItems(
                from: match.departedEpisodeID,
                to: match.successorEpisodeID,
                canonicalFeedURL: canonicalFeedURL,
                modelContext: modelContext
            )
            try migratePlaylistItems(
                from: match.departedEpisodeID,
                to: match.successorEpisodeID,
                canonicalFeedURL: canonicalFeedURL,
                modelContext: modelContext
            )
            let tombstone = SyncTombstoneRecord(
                scope: .episodeProgress,
                feedURL: canonicalFeedURL,
                episodeID: match.departedEpisodeID,
                deletedAt: deletedAt
            )
            modelContext.insert(tombstone)
            progressTombstones.insert(tombstone)
        }
    }

    private static func migrateNotes(
        from oldEpisodeID: String,
        to newEpisodeID: String,
        canonicalFeedURL: String,
        modelContext: ModelContext
    ) throws {
        guard oldEpisodeID != newEpisodeID else { return }
        let notes = try modelContext.fetch(FetchDescriptor<EpisodeNoteRecord>(
            predicate: #Predicate { $0.episodeID == oldEpisodeID || $0.episodeID == newEpisodeID }
        ))
        guard notes.contains(where: { $0.episodeID == oldEpisodeID }) else { return }
        for note in notes {
            note.episodeID = newEpisodeID
            note.podcastID = canonicalFeedURL
        }
        let wholeEpisode = notes.filter(\.isEpisodeWide).sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.noteID < $1.noteID
        }
        // Identity collisions must preserve both texts while keeping one episode note.
        if let kept = wholeEpisode.first, wholeEpisode.count > 1 {
            kept.text = wholeEpisode.map(\.text).joined(separator: "\n\n")
            // The deleted notes' activity carries over, so Most Recent still
            // places the episode by its latest edit.
            let latestActivity = wholeEpisode.map { $0.updatedAt ?? $0.createdAt }.max()
            if let latestActivity, latestActivity > (kept.updatedAt ?? kept.createdAt) {
                kept.updatedAt = latestActivity
            }
            for note in wholeEpisode.dropFirst() { modelContext.delete(note) }
        }
    }

    /// An identity that returns to an ID it once left meets the tombstone that departure wrote, so
    /// the re-keyed row must be stamped past it or the next repair deletes it on every device.
    private static func migrateProgressRecords(
        from oldEpisodeID: String,
        to newEpisodeID: String,
        canonicalFeedURL: String,
        tombstones: SyncDuplicateRepairer.TombstoneIndex,
        modelContext: ModelContext
    ) throws {
        let targetOldID = oldEpisodeID
        let migratingRecords = try modelContext.fetch(
            FetchDescriptor<EpisodeProgressRecord>(
                predicate: #Predicate { record in
                    record.episodeID == targetOldID
                }
            )
        )
        guard !migratingRecords.isEmpty else {
            return
        }

        let targetNewID = newEpisodeID
        let existingRecords = try modelContext.fetch(
            FetchDescriptor<EpisodeProgressRecord>(
                predicate: #Predicate { record in
                    record.episodeID == targetNewID
                }
            )
        )
        // Dropped before the merge: a row repair is about to delete must not outrank the migrated one.
        var liveExistingRecords: [EpisodeProgressRecord] = []
        for record in existingRecords {
            if tombstones.shadowsProgress(
                canonicalFeedURL: canonicalFeedURL,
                episodeID: newEpisodeID,
                updatedAt: record.updatedAt
            ) {
                modelContext.delete(record)
            } else {
                liveExistingRecords.append(record)
            }
        }
        for record in migratingRecords {
            record.episodeID = newEpisodeID
            record.podcastID = canonicalFeedURL
        }

        let group = migratingRecords + liveExistingRecords
        var survivor = group[0]
        if group.count > 1 {
            var mergeResult = SyncRepairResult()
            survivor = SyncDuplicateRepairer.mergeProgressGroup(
                group,
                key: .init(canonicalFeedURL: canonicalFeedURL, episodeID: newEpisodeID),
                modelContext: modelContext,
                result: &mergeResult
            )
        }

        if let clearedAt = tombstones.latestProgressClear(
            canonicalFeedURL: canonicalFeedURL,
            episodeID: newEpisodeID
        ), survivor.updatedAt.timeIntervalSinceReferenceDate <= clearedAt.timeIntervalSinceReferenceDate {
            // A whole second, because CloudKit may round either date.
            survivor.updatedAt = clearedAt.addingTimeInterval(1)
        }
    }

    private static func migrateAdFreePassQueueItems(
        from oldEpisodeID: String,
        to newEpisodeID: String,
        canonicalFeedURL: String,
        modelContext: ModelContext
    ) throws {
        let targetOldID = oldEpisodeID
        let queueItems = try modelContext.fetch(
            FetchDescriptor<AdFreePassQueueItemRecord>(
                predicate: #Predicate { record in
                    record.episodeID == targetOldID
                }
            )
        )
        guard !queueItems.isEmpty else {
            return
        }

        // A successor already queued makes the old items redundant — one pass
        // per episode; re-keying would strand duplicate rows forever.
        let targetNewID = newEpisodeID
        let existingItems = try modelContext.fetch(
            FetchDescriptor<AdFreePassQueueItemRecord>(
                predicate: #Predicate { record in
                    record.episodeID == targetNewID
                }
            )
        )
        guard existingItems.isEmpty else {
            for item in queueItems {
                modelContext.delete(item)
            }
            return
        }

        for item in queueItems {
            item.episodeID = newEpisodeID
            item.podcastID = canonicalFeedURL
        }
    }

    /// Writes no item tombstone: the re-keyed row keeps its `addedAt`, so one would shadow the
    /// row whenever it comes back to the departed pair.
    private static func migratePlaylistItems(
        from oldEpisodeID: String,
        to newEpisodeID: String,
        canonicalFeedURL: String,
        modelContext: ModelContext
    ) throws {
        let targetOldID = oldEpisodeID
        let departedItems = try modelContext.fetch(
            FetchDescriptor<PlaylistItemRecord>(
                predicate: #Predicate { record in
                    record.episodeID == targetOldID
                }
            )
        )
        guard !departedItems.isEmpty else {
            return
        }

        let tombstoneIndex = PlaylistTombstoneIndex(
            try modelContext.fetch(FetchDescriptor<PlaylistTombstoneRecord>())
        )
        var departedItemsByPlaylist: [String: [PlaylistItemRecord]] = [:]
        for item in departedItems {
            if tombstoneIndex.shadowsItem(
                playlistID: item.playlistID,
                episodeID: item.episodeID,
                addedAt: item.addedAt
            ) {
                modelContext.delete(item)
            } else {
                departedItemsByPlaylist[item.playlistID, default: []].append(item)
            }
        }

        let targetNewID = newEpisodeID
        let successorItems = try modelContext.fetch(
            FetchDescriptor<PlaylistItemRecord>(
                predicate: #Predicate { record in
                    record.episodeID == targetNewID
                }
            )
        )
        // A shadowed successor is deleted by the next repair, so it covers nothing; deleting the
        // departed row for it would drop a membership added after that removal.
        let coveredPlaylistIDs = Set(
            successorItems
                .filter { item in
                    !tombstoneIndex.shadowsItem(
                        playlistID: item.playlistID,
                        episodeID: item.episodeID,
                        addedAt: item.addedAt
                    )
                }
                .map(\.playlistID)
        )
        for (playlistID, items) in departedItemsByPlaylist {
            // The kept twin is the one the store's listing and duplicate
            // repair keep, so memory and every device agree on the row,
            // whatever order the store returned them in.
            let keep = coveredPlaylistIDs.contains(playlistID)
                ? nil
                : PlaylistSyncRepairer.keptItem(in: items) ?? items.min(by: PlaylistSyncRepairer.isFresherItem)
            for item in items where item !== keep {
                modelContext.delete(item)
            }
            if let keep {
                keep.episodeID = newEpisodeID
                keep.podcastID = canonicalFeedURL
            }
        }
    }
}
