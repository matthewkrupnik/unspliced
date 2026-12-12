import Foundation

/// Orders a playlist's matching episodes by its saved manual order. Saved
/// episodes keep their order; saved IDs that no longer match are skipped. An
/// episode the order does not list is placed next to its show's
/// closest-dated saved episode, before or after it as the rule would order
/// the two, or, with none, before the first saved episode the rule would put
/// after it. Episodes placed at the same spot follow the rule's order, so an
/// empty saved order reproduces the rule's order. Only a playlist grouped
/// show by show uses this; every other playlist uses `applyAtEnd`.
nonisolated enum ManualPlaylistOrder {
    /// The most episodes a drag saves: each ID is a 64-character hash, and the
    /// order syncs inside the playlist's record.
    static let capacity = 500

    static func apply(
        _ manualOrder: [String],
        to matches: [EpisodeListItemSnapshot],
        precedes: (EpisodeListItemSnapshot, EpisodeListItemSnapshot) -> Bool
    ) -> [EpisodeListItemSnapshot] {
        let (placed, newcomers) = split(manualOrder, matches)
        guard !newcomers.isEmpty else {
            return placed
        }

        let slots = Slots(placed: placed, precedes: precedes)
        var newcomersBySlot: [Int: [EpisodeListItemSnapshot]] = [:]
        for episode in newcomers {
            newcomersBySlot[slots.slot(for: episode, precedes: precedes), default: []].append(episode)
        }

        var ordered: [EpisodeListItemSnapshot] = []
        ordered.reserveCapacity(placed.count + newcomers.count)
        for index in 0...placed.count {
            if let group = newcomersBySlot[index] {
                ordered.append(contentsOf: group.sorted(by: precedes))
            }
            if index < placed.count {
                ordered.append(placed[index])
            }
        }
        return ordered
    }

    /// For a playlist sorted across shows: saved episodes keep their order,
    /// and every episode the order does not list goes before them all when
    /// `newcomersFirst`, otherwise after them all, in the rule's order.
    static func applyAtEnd(
        _ manualOrder: [String],
        to matches: [EpisodeListItemSnapshot],
        newcomersFirst: Bool,
        precedes: (EpisodeListItemSnapshot, EpisodeListItemSnapshot) -> Bool
    ) -> [EpisodeListItemSnapshot] {
        let (placed, newcomers) = split(manualOrder, matches)
        let sortedNewcomers = newcomers.sorted(by: precedes)
        return newcomersFirst ? sortedNewcomers + placed : placed + sortedNewcomers
    }

    /// The matches the order lists, in its order, and the rest in match order.
    private static func split(
        _ manualOrder: [String],
        _ matches: [EpisodeListItemSnapshot]
    ) -> (placed: [EpisodeListItemSnapshot], newcomers: [EpisodeListItemSnapshot]) {
        let matchesByID = Dictionary(matches.map { ($0.episodeID, $0) }, uniquingKeysWith: { first, _ in first })
        var placedIDs = Set<String>()
        let placed = manualOrder.compactMap { episodeID -> EpisodeListItemSnapshot? in
            guard placedIDs.insert(episodeID).inserted else {
                return nil
            }
            return matchesByID[episodeID]
        }
        placedIDs = Set(placed.map(\.episodeID))
        return (placed, matches.filter { !placedIDs.contains($0.episodeID) })
    }

    /// Where a newcomer goes: an index into the saved episodes, before which
    /// it is inserted.
    private struct Slots {
        let placed: [EpisodeListItemSnapshot]
        /// Each show's dated saved episodes, as indices into `placed`.
        private let datedIndicesByShow: [String: [Int]]
        /// `placed` indices in rule order, and the smallest index from each
        /// position on: the saved episodes a newcomer precedes are a suffix of
        /// the rule order, so the first of them in the saved order is a lookup.
        private let ruleOrder: [Int]
        private let smallestIndexFrom: [Int]

        init(
            placed: [EpisodeListItemSnapshot],
            precedes: (EpisodeListItemSnapshot, EpisodeListItemSnapshot) -> Bool
        ) {
            self.placed = placed
            var datedIndicesByShow: [String: [Int]] = [:]
            for (index, episode) in placed.enumerated() where episode.publishedAt != nil {
                datedIndicesByShow[episode.podcastID, default: []].append(index)
            }
            self.datedIndicesByShow = datedIndicesByShow
            ruleOrder = placed.indices.sorted { precedes(placed[$0], placed[$1]) }
            var smallest = Array(repeating: placed.count, count: placed.count + 1)
            for position in placed.indices.reversed() {
                smallest[position] = min(ruleOrder[position], smallest[position + 1])
            }
            smallestIndexFrom = smallest
        }

        func slot(
            for episode: EpisodeListItemSnapshot,
            precedes: (EpisodeListItemSnapshot, EpisodeListItemSnapshot) -> Bool
        ) -> Int {
            if let publishedAt = episode.publishedAt,
               let siblings = datedIndicesByShow[episode.podcastID],
               let nearest = closest(to: publishedAt, among: siblings) {
                return precedes(episode, placed[nearest]) ? nearest : nearest + 1
            }
            return smallestIndexFrom[firstRulePosition(after: episode, precedes: precedes)]
        }

        /// Ties go to the earlier saved episode.
        private func closest(to date: Date, among indices: [Int]) -> Int? {
            indices.min { lhs, rhs in
                distance(from: date, to: lhs) < distance(from: date, to: rhs)
            }
        }

        private func distance(from date: Date, to index: Int) -> TimeInterval {
            abs((placed[index].publishedAt ?? date).timeIntervalSince(date))
        }

        /// The first position in `ruleOrder` whose episode `episode` precedes.
        private func firstRulePosition(
            after episode: EpisodeListItemSnapshot,
            precedes: (EpisodeListItemSnapshot, EpisodeListItemSnapshot) -> Bool
        ) -> Int {
            var lower = 0
            var upper = ruleOrder.count
            while lower < upper {
                let middle = (lower + upper) / 2
                if precedes(episode, placed[ruleOrder[middle]]) {
                    upper = middle
                } else {
                    lower = middle + 1
                }
            }
            return lower
        }
    }
}
