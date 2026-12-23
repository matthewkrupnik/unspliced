import Foundation
import OpenCastCore

enum CarPlayBrowseModelBuilder {
    static func library(
        subscriptions: [SubscriptionRecord],
        library: LibraryStore,
        isLoading: Bool,
        limits: CarPlayListLimits
    ) -> CarPlayBrowseSnapshot {
        let rows = subscriptions.prefix(limits.maximumItemCount * 2).map { subscription in
            CarPlayListRow.podcast(
                CarPlayPodcastRow(
                    feedURL: subscription.feedURL,
                    title: subscription.title,
                    artworkURL: subscription.artworkURL
                        ?? library.podcastCache(for: subscription.feedURL)?.artworkURL
                )
            )
        }

        return makeSnapshot(
            title: "Library",
            sections: [CarPlayListSection(header: nil, rows: rows)],
            continuationTitle: "More Shows",
            emptyTitleVariants: ["No Shows Yet", "No Shows"],
            emptySubtitleVariants: ["Shows you subscribe to appear here."],
            isLoading: isLoading,
            limits: limits
        )
    }

    static func downloads(
        records: [EpisodeDownloadRecord],
        library: LibraryStore,
        nowPlaying: CarPlayNowPlayingState,
        isLoading: Bool,
        limits: CarPlayListLimits
    ) -> CarPlayBrowseSnapshot {
        let model = DownloadsListModel.make(records: records, library: library)
        let rows = model.downloaded.prefix(limits.maximumItemCount * 2).map { item in
            CarPlayListRow.episode(
                episodeRow(
                    for: item.episode,
                    detailText: item.episode.podcastTitle,
                    library: library,
                    downloadedEpisodeIDs: [item.episode.episodeID],
                    nowPlaying: nowPlaying
                )
            )
        }

        return makeSnapshot(
            title: "Downloads",
            sections: [CarPlayListSection(header: nil, rows: rows)],
            continuationTitle: "More Downloads",
            emptyTitleVariants: ["No Downloads", "None"],
            emptySubtitleVariants: ["Episodes you download appear here."],
            isLoading: isLoading,
            limits: limits
        )
    }

    static func episodes(
        forPodcastID podcastID: String,
        title: String,
        library: LibraryStore,
        downloadRecords: [EpisodeDownloadRecord],
        episodeListSettings: PodcastEpisodeListSettingsStore,
        nowPlaying: CarPlayNowPlayingState,
        isLoading: Bool,
        limits: CarPlayListLimits
    ) -> CarPlayBrowseSnapshot {
        let model = PodcastEpisodeListModel.make(
            episodes: library.episodes(forPodcastID: podcastID),
            filter: episodeListSettings.filter(forPodcastID: podcastID),
            sortOrder: episodeListSettings.sortOrder(forPodcastID: podcastID),
            library: library,
            downloadRecords: downloadRecords
        )
        let downloadedEpisodeIDs = completedDownloadEpisodeIDs(in: downloadRecords)
        let rows = model.episodes.prefix(limits.maximumItemCount * 2).map { episode in
            CarPlayListRow.episode(
                episodeRow(
                    for: episode,
                    detailText: episode.publishedAt.map(Self.publishedText),
                    library: library,
                    downloadedEpisodeIDs: downloadedEpisodeIDs,
                    nowPlaying: nowPlaying
                )
            )
        }

        return makeSnapshot(
            title: title,
            sections: [CarPlayListSection(header: nil, rows: rows)],
            continuationTitle: "More Episodes",
            emptyTitleVariants: ["No Episodes", "None"],
            emptySubtitleVariants: ["No episodes match this show's filter."],
            isLoading: isLoading,
            limits: limits
        )
    }

    /// The car's first tab, as on the phone: the playlists in the store's
    /// order, which is the collection preference the phone shows, led by the
    /// loaded episode when there is one. Each row shows the playlist's
    /// cover in its chosen color, as on the phone. A nil count leaves
    /// the detail line empty rather than claiming "No episodes" before the
    /// library it counts over has loaded.
    static func playlists(
        _ summaries: [PlaylistSummary],
        episodeCount: (PlaylistSummary) -> Int?,
        currentEpisode: Episode?,
        downloadRecords: [EpisodeDownloadRecord],
        nowPlaying: CarPlayNowPlayingState,
        isLoading: Bool,
        limits: CarPlayListLimits
    ) -> CarPlayBrowseSnapshot {
        var sections: [CarPlayListSection] = []

        if let currentEpisode {
            sections.append(
                CarPlayListSection(
                    header: "Continue",
                    rows: [
                        .episode(
                            continueRow(
                                for: currentEpisode,
                                downloadedEpisodeIDs: completedDownloadEpisodeIDs(in: downloadRecords),
                                nowPlaying: nowPlaying
                            )
                        )
                    ]
                )
            )
        }

        let playlistRows = summaries.prefix(limits.maximumItemCount * 2).map { summary -> CarPlayListRow in
            .playlist(
                CarPlayPlaylistRow(
                    playlistID: summary.playlistID,
                    title: summary.name,
                    detailText: episodeCount(summary).map {
                        PlaylistSummaryText.line(itemCount: $0, totalDuration: 0)
                    },
                    tint: summary.tint
                )
            )
        }
        sections.append(
            CarPlayListSection(header: sections.isEmpty ? nil : "Playlists", rows: playlistRows)
        )

        return makeSnapshot(
            title: "Playlists",
            sections: sections,
            continuationTitle: "More Playlists",
            emptyTitleVariants: ["No Playlists", "None"],
            emptySubtitleVariants: ["Create playlists from Unspliced on your phone."],
            isLoading: isLoading,
            limits: limits
        )
    }

    static func playlistEpisodes(
        playlistID: String,
        title: String,
        episodes: [EpisodeListItemSnapshot],
        library: LibraryStore,
        downloadRecords: [EpisodeDownloadRecord],
        nowPlaying: CarPlayNowPlayingState,
        isLoading: Bool,
        limits: CarPlayListLimits
    ) -> CarPlayBrowseSnapshot {
        let downloadedEpisodeIDs = completedDownloadEpisodeIDs(in: downloadRecords)
        let rows = episodes.prefix(limits.maximumItemCount * 2).map { episode in
            CarPlayListRow.episode(
                episodeRow(
                    for: episode,
                    detailText: episode.podcastTitle,
                    library: library,
                    downloadedEpisodeIDs: downloadedEpisodeIDs,
                    nowPlaying: nowPlaying,
                    sourcePlaylistID: playlistID
                )
            )
        }

        return makeSnapshot(
            title: title,
            sections: [CarPlayListSection(header: nil, rows: rows)],
            continuationTitle: "More Episodes",
            emptyTitleVariants: ["Nothing to Play", "Empty"],
            emptySubtitleVariants: ["This playlist has no episodes to play."],
            isLoading: isLoading,
            limits: limits
        )
    }

    private static func makeSnapshot(
        title: String,
        sections: [CarPlayListSection],
        continuationTitle: String,
        emptyTitleVariants: [String],
        emptySubtitleVariants: [String],
        isLoading: Bool,
        limits: CarPlayListLimits
    ) -> CarPlayBrowseSnapshot {
        let truncated = truncate(
            sections: sections,
            limits: limits,
            continuationTitle: continuationTitle
        )
        // Loading copy shows only while the list is empty, so a populated list stays equal across
        // hydration and costs no re-render.
        let isLoadingEmpty = isLoading && truncated.sections.isEmpty

        return CarPlayBrowseSnapshot(
            title: title,
            sections: truncated.sections,
            emptyTitleVariants: isLoadingEmpty ? ["Loading…"] : emptyTitleVariants,
            emptySubtitleVariants: isLoadingEmpty ? [] : emptySubtitleVariants,
            showsSpinnerWhileEmpty: isLoadingEmpty,
            continuation: truncated.continuation
        )
    }

    /// Slices to the head unit's ceilings, spending the last visible slot on a
    /// "Show More" row that reaches exactly one further page.
    private static func truncate(
        sections: [CarPlayListSection],
        limits: CarPlayListLimits,
        continuationTitle: String
    ) -> (sections: [CarPlayListSection], continuation: CarPlayListContinuation?) {
        let populated = sections.filter { !$0.rows.isEmpty }
        let kept = populated.prefix(limits.maximumSectionCount)
        var tail = populated.dropFirst(limits.maximumSectionCount).flatMap(\.rows)
        let keptRowCount = kept.reduce(0) { $0 + $1.rows.count }

        guard keptRowCount > limits.maximumItemCount || !tail.isEmpty else {
            return (Array(kept), nil)
        }

        guard limits.allowsContinuation, limits.maximumItemCount > 1 else {
            return (sliced(kept, budget: limits.maximumItemCount).sections, nil)
        }

        let visible = sliced(kept, budget: limits.maximumItemCount - 1)
        tail = visible.overflow + tail
        guard !tail.isEmpty, let lastSection = visible.sections.last else {
            return (visible.sections, nil)
        }

        var markedSections = visible.sections
        markedSections[markedSections.count - 1] = CarPlayListSection(
            header: lastSection.header,
            rows: lastSection.rows + [.showMore]
        )

        return (
            markedSections,
            CarPlayListContinuation(
                title: continuationTitle,
                sections: [
                    CarPlayListSection(header: nil, rows: Array(tail.prefix(limits.maximumItemCount)))
                ]
            )
        )
    }

    private static func sliced(
        _ sections: ArraySlice<CarPlayListSection>,
        budget: Int
    ) -> (sections: [CarPlayListSection], overflow: [CarPlayListRow]) {
        var remaining = budget
        var visible: [CarPlayListSection] = []
        var overflow: [CarPlayListRow] = []

        for section in sections {
            let take = min(max(remaining, 0), section.rows.count)
            if take > 0 {
                visible.append(
                    CarPlayListSection(header: section.header, rows: Array(section.rows.prefix(take)))
                )
            }
            overflow.append(contentsOf: section.rows.dropFirst(take))
            remaining -= take
        }

        return (visible, overflow)
    }

    private static func episodeRow(
        for episode: EpisodeListItemSnapshot,
        detailText: String?,
        library: LibraryStore,
        downloadedEpisodeIDs: Set<String>,
        nowPlaying: CarPlayNowPlayingState,
        sourcePlaylistID: String? = nil
    ) -> CarPlayEpisodeRow {
        CarPlayEpisodeRow(
            episodeID: episode.episodeID,
            title: episode.title,
            detailText: detailText,
            artworkURL: episode.artworkURL,
            // The progress record is rewritten every few seconds while playing; reading it then
            // would rebuild the car lists on that cadence.
            playbackProgress: nowPlaying.isActivelyPlaying(episode.episodeID)
                ? nil
                : visibleProgress(for: episode, library: library),
            isPlaying: nowPlaying.isActivelyPlaying(episode.episodeID),
            isDownloaded: downloadedEpisodeIDs.contains(episode.episodeID),
            sourcePlaylistID: sourcePlaylistID
        )
    }

    private static func continueRow(
        for episode: Episode,
        downloadedEpisodeIDs: Set<String>,
        nowPlaying: CarPlayNowPlayingState
    ) -> CarPlayEpisodeRow {
        CarPlayEpisodeRow(
            episodeID: episode.id.rawValue,
            title: episode.title,
            detailText: episode.podcastTitle,
            artworkURL: episode.artworkURL?.absoluteString,
            playbackProgress: nil,
            isPlaying: nowPlaying.isActivelyPlaying(episode.id.rawValue),
            isDownloaded: downloadedEpisodeIDs.contains(episode.id.rawValue),
            sourcePlaylistID: nil
        )
    }

    private static func visibleProgress(
        for episode: EpisodeListItemSnapshot,
        library: LibraryStore
    ) -> Double? {
        let progress = library.progressSummary(for: episode)
        return progress.hasVisibleProgress ? progress.fractionCompleted : nil
    }

    private static func completedDownloadEpisodeIDs(in records: [EpisodeDownloadRecord]) -> Set<String> {
        records.completedEpisodeIDs
    }

    private static func publishedText(_ publishedAt: Date) -> String {
        publishedAt.formatted(.dateTime.month(.abbreviated).day().year())
    }
}
