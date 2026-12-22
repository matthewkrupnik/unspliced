import Observation

/// Opens the episode a notification names without waiting for its feed: a
/// cached episode at once, any other through its show's page, going on to the
/// episode once the refresh brings it.
@Observable
final class EpisodeNotificationOpener {
    /// The latest notification, while its show page waits for the episode.
    private(set) var awaitedRoute: RemoteEpisodeNotificationRoute?

    @discardableResult
    func open(
        _ route: RemoteEpisodeNotificationRoute,
        hasEpisode: @escaping () -> Bool,
        refresh: @escaping () async -> Void,
        openRoute: (AppRoute) -> Void,
        continueToEpisode: @escaping () -> Void
    ) -> Task<Void, Never> {
        guard !hasEpisode() else {
            awaitedRoute = nil
            openRoute(.episodeDetail(id: route.episodeID))
            return Task { await refresh() }
        }

        awaitedRoute = route
        openRoute(.podcastDetail(feedURL: route.feedURL))
        return Task {
            await refresh()
            guard awaitedRoute == route else {
                return
            }
            awaitedRoute = nil
            if hasEpisode() {
                continueToEpisode()
            }
        }
    }

    /// The listener left the show page: the episode must not open later, even
    /// if they come back.
    func stopAwaiting() {
        awaitedRoute = nil
    }
}
