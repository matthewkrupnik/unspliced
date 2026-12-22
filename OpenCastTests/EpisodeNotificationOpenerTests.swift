import Foundation
import Testing
@testable import OpenCast

@MainActor
@Suite("Episode notification opener")
struct EpisodeNotificationOpenerTests {
    private final class Navigation {
        var cachedEpisodeIDs: Set<String> = []
        var openedRoutes: [AppRoute] = []
        var refreshedEpisodeIDs: [String] = []
    }

    private let opener = EpisodeNotificationOpener()
    private let navigation = Navigation()

    @Test("A cached episode opens before its feed refresh finishes, and the feed still refreshes")
    func cachedEpisodeOpensAtOnce() async {
        let network = AsyncTestGate()
        navigation.cachedEpisodeIDs = ["one"]

        let task = open("one", network: network)

        #expect(navigation.openedRoutes == [.episodeDetail(id: "one")])
        #expect(navigation.refreshedEpisodeIDs.isEmpty)
        await network.release()
        await task.value
        #expect(navigation.refreshedEpisodeIDs == ["one"])
        #expect(navigation.openedRoutes == [.episodeDetail(id: "one")])
    }

    @Test("An uncached episode opens its show at once, then the episode the refresh brings")
    func uncachedEpisodeFollowsItsShow() async {
        let network = AsyncTestGate()

        let task = open("one", network: network)

        #expect(navigation.openedRoutes == [.podcastDetail(feedURL: feedURL)])
        await network.release()
        await task.value
        #expect(navigation.openedRoutes == [.podcastDetail(feedURL: feedURL), .episodeDetail(id: "one")])
        #expect(opener.awaitedRoute == nil)
    }

    @Test("A refresh that does not bring the episode leaves the show open")
    func missingEpisodeStaysOnShow() async {
        let network = AsyncTestGate()
        await network.release()

        await open("one", network: network, refreshBringsEpisode: false).value

        #expect(navigation.openedRoutes == [.podcastDetail(feedURL: feedURL)])
    }

    @Test("Leaving the show page keeps the refreshed episode from opening")
    func leavingShowStopsEpisode() async {
        let network = AsyncTestGate()
        let task = open("one", network: network)

        opener.stopAwaiting()
        await network.release()
        await task.value

        #expect(navigation.openedRoutes == [.podcastDetail(feedURL: feedURL)])
    }

    @Test("A second notification opens during the first one's refresh and replaces it")
    func secondNotificationReplacesFirst() async {
        let firstNetwork = AsyncTestGate()
        let secondNetwork = AsyncTestGate()
        let first = open("one", network: firstNetwork)
        let second = open("two", network: secondNetwork)
        #expect(navigation.openedRoutes == [.podcastDetail(feedURL: feedURL), .podcastDetail(feedURL: feedURL)])

        await firstNetwork.release()
        await first.value
        #expect(navigation.openedRoutes.count == 2)

        await secondNetwork.release()
        await second.value
        #expect(navigation.openedRoutes.last == .episodeDetail(id: "two"))
        #expect(navigation.openedRoutes.count == 3)
    }

    @Test("An opening route replaces ordinary sheets but not onboarding or an OPML import")
    func sheetsYieldingToRoutes() {
        #expect(SheetDestination.helpTopic(id: "topic").yieldsToOpenedRoute)
        #expect(SheetDestination.addByFeedURL(onGoToShow: { _ in }).yieldsToOpenedRoute)
        #expect(!SheetDestination.onboarding.yieldsToOpenedRoute)
        #expect(!SheetDestination.importOPMLFile(URL(filePath: "/shows.opml")).yieldsToOpenedRoute)
    }

    private let feedURL = "https://example.com/feed.xml"

    private func open(
        _ episodeID: String,
        network: AsyncTestGate,
        refreshBringsEpisode: Bool = true
    ) -> Task<Void, Never> {
        let navigation = navigation
        return opener.open(
            RemoteEpisodeNotificationRoute(feedURL: feedURL, episodeID: episodeID),
            hasEpisode: { navigation.cachedEpisodeIDs.contains(episodeID) },
            refresh: {
                await network.wait()
                navigation.refreshedEpisodeIDs.append(episodeID)
                if refreshBringsEpisode {
                    navigation.cachedEpisodeIDs.insert(episodeID)
                }
            },
            openRoute: { navigation.openedRoutes.append($0) },
            continueToEpisode: { navigation.openedRoutes.append(.episodeDetail(id: episodeID)) }
        )
    }
}
