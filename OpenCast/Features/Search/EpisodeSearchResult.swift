import Foundation

struct EpisodeSearchResult: Identifiable {
    let episode: EpisodeListItemSnapshot
    let transcriptStartTime: TimeInterval?
    private let highlights: EpisodeSearchHighlights

    /// The texts are built when a row first shows them: a broad search has far more results than
    /// anyone scrolls to.
    init(
        episode: EpisodeListItemSnapshot,
        highlightedTitle: @autoclosure @escaping () -> AttributedString,
        highlightedPodcastTitle: @autoclosure @escaping () -> AttributedString,
        snippet: @autoclosure @escaping () -> AttributedString?,
        transcriptStartTime: TimeInterval? = nil
    ) {
        self.episode = episode
        self.transcriptStartTime = transcriptStartTime
        highlights = EpisodeSearchHighlights(
            makeTitle: highlightedTitle,
            makePodcastTitle: highlightedPodcastTitle,
            makeSnippet: snippet
        )
    }

    var highlightedTitle: AttributedString {
        highlights.title
    }

    var highlightedPodcastTitle: AttributedString {
        highlights.podcastTitle
    }

    var snippet: AttributedString? {
        highlights.snippet
    }

    var id: String {
        episode.episodeID
    }
}

/// Shared by every copy of its result, so a row that renders again reuses the texts.
private final class EpisodeSearchHighlights {
    private(set) lazy var title = makeTitle()
    private(set) lazy var podcastTitle = makePodcastTitle()
    private(set) lazy var snippet = makeSnippet()

    private let makeTitle: () -> AttributedString
    private let makePodcastTitle: () -> AttributedString
    private let makeSnippet: () -> AttributedString?

    init(
        makeTitle: @escaping () -> AttributedString,
        makePodcastTitle: @escaping () -> AttributedString,
        makeSnippet: @escaping () -> AttributedString?
    ) {
        self.makeTitle = makeTitle
        self.makePodcastTitle = makePodcastTitle
        self.makeSnippet = makeSnippet
    }
}
