import Foundation

/// Evaluates a playlist's rule over the subscribed library. MainActor:
/// progress lookups and the status clause read MainActor stores. Inputs a
/// rule does not need stay unread — the download records without Downloaded
/// Only, the reference date without an age clause, progress for All
/// Episodes — so an evaluation inside a view body observes only what the
/// rule depends on.
enum SmartPlaylistEvaluator {
    static func make(
        rule: PlaylistRule,
        library: LibraryStore,
        downloadRecords: @autoclosure () -> [EpisodeDownloadRecord],
        now: @autoclosure () -> Date
    ) -> [EpisodeListItemSnapshot] {
        let rule = rule.normalized()
        let downloadedEpisodeIDs: Set<String>? = rule.downloadedOnly
            ? downloadRecords().completedEpisodeIDs
            : nil
        let matches = matcher(rule: rule, library: library, downloadedEpisodeIDs: downloadedEpisodeIDs, now: now())

        // Two or more listed shows play show by show in the listed order,
        // unless the rule sorts across them; All Shows and a single show have
        // nothing to group and always sort across shows. The sort order
        // applies within a show, and the episode ID settles ties, since
        // Newest First has none of its own.
        let sortsAcrossShows = rule.sortsAcrossShows == true || (rule.podcastIDs?.count ?? 0) <= 1
        let showRanks = sortsAcrossShows ? [:] : rule.podcastIDs.map { podcastIDs in
            Dictionary(podcastIDs.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        } ?? [:]
        let sortOrder = rule.sortOrder
        func precedes(_ lhs: EpisodeListItemSnapshot, _ rhs: EpisodeListItemSnapshot) -> Bool {
            let lhsRank = showRanks[lhs.podcastID] ?? 0
            let rhsRank = showRanks[rhs.podcastID] ?? 0
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return sortOrder.areInIncreasingOrder(lhs, rhs)
                || (!sortOrder.areInIncreasingOrder(rhs, lhs) && lhs.episodeID < rhs.episodeID)
        }

        // Downloaded Only reads its handful of downloads instead of the whole
        // library. The library itself is already in Newest First order with
        // the same episode ID tie-break, so with no shows to group that
        // order needs no sort and stops at the limit.
        let source = downloadedEpisodeIDs.map { episodeIDs in
            episodeIDs.compactMap { library.episode(with: $0) }
        } ?? library.episodes

        // A saved order can place any match first, so it orders every match
        // before the limit applies. Sorted across shows, episodes the order
        // does not list go at the top for Newest First and the bottom for
        // Oldest First.
        if let manualOrder = rule.manualOrder {
            let ordered = sortsAcrossShows
                ? ManualPlaylistOrder.applyAtEnd(
                    manualOrder,
                    to: source.filter(matches),
                    newcomersFirst: sortOrder == .newestFirst,
                    precedes: precedes
                )
                : ManualPlaylistOrder.apply(manualOrder, to: source.filter(matches), precedes: precedes)
            return rule.limit.map { Array(ordered.prefix($0)) } ?? ordered
        }

        let showIDs = rule.podcastIDs.map { Set($0) }
        let isInSourceOrder = downloadedEpisodeIDs == nil
            && sortOrder == .newestFirst
            && sortsAcrossShows
        let limit = rule.limit
        var episodes: [EpisodeListItemSnapshot] = []
        for episode in source {
            if let showIDs, !showIDs.contains(episode.podcastID) {
                continue
            }
            if isInSourceOrder {
                guard matches(episode) else {
                    continue
                }
                episodes.append(episode)
                if episodes.count == limit {
                    break
                }
                continue
            }
            guard let limit else {
                if matches(episode) {
                    episodes.append(episode)
                }
                continue
            }
            // A bounded, ordered top-`limit` buffer; the order check runs
            // before the clauses so a full buffer skips progress lookups.
            if episodes.count == limit, let last = episodes.last, !precedes(episode, last) {
                continue
            }
            guard matches(episode) else {
                continue
            }
            if episodes.count == limit {
                episodes.removeLast()
            }
            episodes.insert(episode, at: insertionIndex(of: episode, in: episodes, by: precedes))
        }
        if !isInSourceOrder, limit == nil {
            episodes.sort(by: precedes)
        }
        return episodes
    }

    /// The IDs in `episodeIDs` whose episodes the rule still matches,
    /// ignoring its limit: an ID whose episode left the library, or the
    /// rule's shows, is not among them.
    static func matchingEpisodeIDs(
        _ episodeIDs: [String],
        rule: PlaylistRule,
        library: LibraryStore,
        downloadRecords: @autoclosure () -> [EpisodeDownloadRecord],
        now: @autoclosure () -> Date
    ) -> Set<String> {
        let rule = rule.normalized()
        let downloadedEpisodeIDs: Set<String>? = rule.downloadedOnly
            ? downloadRecords().completedEpisodeIDs
            : nil
        let matches = matcher(rule: rule, library: library, downloadedEpisodeIDs: downloadedEpisodeIDs, now: now())
        return Set(episodeIDs.filter { episodeID in
            library.episode(with: episodeID).map(matches) ?? false
        })
    }

    /// The IDs in `episodeIDs` that a saved order can drop for every device:
    /// finished episodes under a rule that lists no finished ones. Played
    /// state syncs; a missing episode or download may be missing only here,
    /// and no other clause rules an episode out for good.
    static func finishedEpisodeIDs(
        _ episodeIDs: [String],
        rule: PlaylistRule,
        library: LibraryStore
    ) -> Set<String> {
        guard rule.status == .unplayed || rule.status == .inProgress else {
            return []
        }
        return Set(episodeIDs.filter { episodeID in
            library.episode(with: episodeID).map { library.progressSummary(for: $0).isCompleted } ?? false
        })
    }

    /// The rule's clauses for one episode, its shows first. The reference
    /// date is read only by an age clause.
    private static func matcher(
        rule: PlaylistRule,
        library: LibraryStore,
        downloadedEpisodeIDs: Set<String>?,
        now: @autoclosure () -> Date
    ) -> (EpisodeListItemSnapshot) -> Bool {
        let showIDs = rule.podcastIDs.map { Set($0) }
        let minimumDuration = rule.minimumMinutes.map { TimeInterval($0) * 60 }
        let maximumDuration = rule.maximumMinutes.map { TimeInterval($0) * 60 }
        let checksLength = minimumDuration != nil || maximumDuration != nil
        let earliestPublishedAt: Date? = if let maximumAgeDays = rule.maximumAgeDays {
            now().addingTimeInterval(-TimeInterval(maximumAgeDays) * 86_400)
        } else {
            nil
        }

        // Cheapest clauses first; the status clause reads progress lazily.
        return { episode in
            if let showIDs, !showIDs.contains(episode.podcastID) {
                return false
            }
            if checksLength {
                guard let duration = sanitizedDuration(episode.duration) else {
                    return false
                }
                if let minimumDuration, duration < minimumDuration {
                    return false
                }
                if let maximumDuration, duration >= maximumDuration {
                    return false
                }
            }
            if let earliestPublishedAt {
                guard let publishedAt = episode.publishedAt,
                      publishedAt.timeIntervalSinceReferenceDate >= earliestPublishedAt.timeIntervalSinceReferenceDate
                else {
                    return false
                }
            }
            if let downloadedEpisodeIDs, !downloadedEpisodeIDs.contains(episode.episodeID) {
                return false
            }
            return rule.status.includes(progress: library.progressSummary(for: episode), isDownloaded: false)
        }
    }

    private static func insertionIndex(
        of episode: EpisodeListItemSnapshot,
        in episodes: [EpisodeListItemSnapshot],
        by precedes: (EpisodeListItemSnapshot, EpisodeListItemSnapshot) -> Bool
    ) -> Int {
        var lower = 0
        var upper = episodes.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if precedes(episode, episodes[middle]) {
                upper = middle
            } else {
                lower = middle + 1
            }
        }
        return lower
    }
}
