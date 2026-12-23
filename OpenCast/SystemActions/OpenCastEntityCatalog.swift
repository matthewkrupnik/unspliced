import Foundation

nonisolated struct OpenCastEntityCatalog: Sendable {
    static let queryLimit = 100
    static let episodesPerShow = 100
    let shows: [OpenCastPodcastEntity]
    let episodes: [OpenCastEpisodeEntity]

    /// The library values a catalog is built from, copied so the build can leave the main actor.
    nonisolated struct Source: Sendable {
        let shows: [(id: String, title: String)]
        let episodes: [EpisodeListItemSnapshot]

        @MainActor
        init(library: LibraryStore) {
            shows = library.subscriptions.filter { library.activePodcastIDs.contains($0.feedURL) }
                .map { (id: $0.feedURL, title: $0.title) }
            episodes = library.episodes
        }
    }

    @concurrent
    static func make(from source: Source) async throws -> Self {
        let shows = source.shows.map { OpenCastPodcastEntity(id: $0.id, title: $0.title) }
            .sorted { ($0.title, $0.id) < ($1.title, $1.id) }
        let episodesByPodcastID = Dictionary(grouping: source.episodes, by: \.podcastID)
        var episodes: [OpenCastEpisodeEntity] = []
        for show in shows {
            try Task.checkCancellation()
            episodes += (episodesByPodcastID[show.id] ?? []).sorted(by: Self.newestFirst)
                .prefix(Self.episodesPerShow).map { OpenCastEpisodeEntity(episode: $0, show: show) }
        }
        return Self(shows: shows, episodes: episodes)
    }

    static func newestFirst(_ lhs: EpisodeListItemSnapshot, _ rhs: EpisodeListItemSnapshot) -> Bool {
        if lhs.publishedAt != rhs.publishedAt {
            return (lhs.publishedAt ?? .distantPast) > (rhs.publishedAt ?? .distantPast)
        }
        return lhs.episodeID < rhs.episodeID
    }
}
