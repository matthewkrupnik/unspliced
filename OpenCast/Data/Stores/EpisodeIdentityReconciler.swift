import Foundation
import OpenCastCore

nonisolated enum EpisodeIdentityReconciler {
    struct Candidate: Equatable, Sendable {
        let episodeID: String
        let guid: String?
        let audioURL: String?
        let title: String
        let publishedAt: Date?

        init(
            episodeID: String,
            guid: String?,
            audioURL: String?,
            title: String,
            publishedAt: Date?
        ) {
            self.episodeID = episodeID
            self.guid = guid
            self.audioURL = audioURL
            self.title = title
            self.publishedAt = publishedAt
        }

        init(episode: Episode) {
            self.init(
                episodeID: episode.id.rawValue,
                guid: episode.guid,
                audioURL: episode.audioURL?.absoluteString,
                title: episode.title,
                publishedAt: episode.publishedAt
            )
        }

        init(listItem: EpisodeListItemSnapshot) {
            self.init(
                episodeID: listItem.episodeID,
                guid: listItem.guid,
                audioURL: listItem.audioURL,
                title: listItem.title,
                publishedAt: listItem.publishedAt
            )
        }
    }

    struct Match: Equatable, Sendable {
        let departedEpisodeID: String
        let successorEpisodeID: String
    }

    @concurrent
    static func matchesConcurrently(departed: [Candidate], successors: [Candidate]) async -> [Match] {
        matches(departed: departed, successors: successors)
    }

    static func matches(departed: [Candidate], successors: [Candidate]) -> [Match] {
        var departedPool = departed
        var successorPool = successors
        var matches: [Match] = []

        let tiers: [(Candidate) -> String?] = [
            guidKey,
            audioURLKey,
            { candidate in
                candidate.publishedAt.map { publishedAt in
                    "\(EpisodeIdentity.normalizedTitle(candidate.title))|\(Int(publishedAt.timeIntervalSince1970))"
                }
            }
        ]

        for tier in tiers {
            matchTier(
                departed: &departedPool,
                successors: &successorPool,
                matches: &matches,
                key: tier
            )
        }
        matchTier(
            departed: &departedPool,
            successors: &successorPool,
            matches: &matches,
            key: { candidate in
                let title = EpisodeIdentity.normalizedTitle(candidate.title)
                return title == untitledEpisodeTitle ? nil : title.nilIfEmpty
            },
            accepts: { !hasConflictingIdentity($0, $1) }
        )

        return matches
    }

    /// The feed parser's placeholder for an item without a title, normalized.
    private static let untitledEpisodeTitle = EpisodeIdentity.normalizedTitle("Untitled Episode")

    /// Bulletins reuse one title for different episodes, so a title pairs two rows only when
    /// nothing else both carry says otherwise. A missed match leaves a duplicate; a wrong one hands
    /// the new episode the old one's progress, notes and files.
    private static func hasConflictingIdentity(_ departed: Candidate, _ successor: Candidate) -> Bool {
        func differ<Value: Equatable>(_ lhs: Value?, _ rhs: Value?) -> Bool {
            guard let lhs, let rhs else {
                return false
            }
            return lhs != rhs
        }
        return differ(guidKey(departed), guidKey(successor))
            || differ(audioURLKey(departed), audioURLKey(successor))
            || differ(departed.publishedAt, successor.publishedAt)
    }

    private static func guidKey(_ candidate: Candidate) -> String? {
        candidate.guid?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    private static func audioURLKey(_ candidate: Candidate) -> String? {
        candidate.audioURL.map(URLCanonicalizer.canonicalString(forRawString:))
    }

    private static func matchTier(
        departed: inout [Candidate],
        successors: inout [Candidate],
        matches: inout [Match],
        key: (Candidate) -> String?,
        accepts: (_ departed: Candidate, _ successor: Candidate) -> Bool = { _, _ in true }
    ) {
        guard !departed.isEmpty, !successors.isEmpty else {
            return
        }

        let departedByKey = candidateCountsByKey(departed, key: key)
        let successorsByKey = candidateCountsByKey(successors, key: key)

        var matchedDepartedIDs = Set<String>()
        var matchedSuccessorIDs = Set<String>()
        for (tierKey, departedGroup) in departedByKey where departedGroup.count == 1 {
            guard let successorGroup = successorsByKey[tierKey], successorGroup.count == 1,
                  accepts(departedGroup[0], successorGroup[0])
            else {
                continue
            }
            matches.append(
                Match(
                    departedEpisodeID: departedGroup[0].episodeID,
                    successorEpisodeID: successorGroup[0].episodeID
                )
            )
            matchedDepartedIDs.insert(departedGroup[0].episodeID)
            matchedSuccessorIDs.insert(successorGroup[0].episodeID)
        }

        departed.removeAll { matchedDepartedIDs.contains($0.episodeID) }
        successors.removeAll { matchedSuccessorIDs.contains($0.episodeID) }
    }

    private static func candidateCountsByKey(
        _ candidates: [Candidate],
        key: (Candidate) -> String?
    ) -> [String: [Candidate]] {
        var groups: [String: [Candidate]] = [:]
        for candidate in candidates {
            guard let candidateKey = key(candidate) else {
                continue
            }
            groups[candidateKey, default: []].append(candidate)
        }
        return groups
    }
}

nonisolated private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
