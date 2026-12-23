import Foundation

struct EpisodeSearchRequestKey: Equatable, Sendable {
    let query: String
    let mode: EpisodeSearchMode
    let corpus: EpisodeSearchCorpusKey
    /// Beside the corpus, not in it: results from before the index was ready stay on screen while
    /// the search runs again.
    let indexReadyRevision: Int

    init(
        episodes: [EpisodeListItemSnapshot],
        query: String,
        mode: EpisodeSearchMode,
        corpusRevision: Int? = nil,
        indexReadyRevision: Int = 0
    ) {
        self.query = query
        self.mode = mode
        self.indexReadyRevision = indexReadyRevision
        corpus = EpisodeSearchCorpusKey(
            episodes: episodes,
            sourceRevision: corpusRevision
        )
    }
}
