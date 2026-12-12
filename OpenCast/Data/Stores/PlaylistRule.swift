import Foundation

/// A playlist's saved rule, stored as JSON in `PlaylistRecord.ruleJSON`.
/// Clauses combine with AND and are evaluated over the subscribed library.
/// Listed shows play show by show, in the listed order, with `sortOrder`
/// ordering each show's episodes; All Shows sorts across every show, and so
/// do listed shows when `sortsAcrossShows` is set.
/// A `manualOrder`, saved by dragging rows, overrides that order; the rule's
/// order then only places episodes the saved order does not list.
/// Every optional defaults to nil and an absent key decodes to that nil, so
/// only `.default` carries a limit.
nonisolated struct PlaylistRule: Codable, Hashable, Sendable {
    static let currentVersion = 1
    static let statusOptions: [PodcastEpisodeFilter] = [.all, .unplayed, .inProgress, .played]
    static let agePresets: [Int?] = [nil, 7, 14, 30, 90, 365]
    static let limitPresets: [Int?] = [10, 25, 50, 100, nil]
    /// The orders a show's episodes can take within a playlist.
    static let sortOptions: [PodcastEpisodeSortOrder] = [.oldestFirst, .newestFirst]
    /// Unplayed, all shows, oldest first, 25 episodes.
    static let `default` = PlaylistRule(limit: 25)

    var version = PlaylistRule.currentVersion
    /// Canonical feed URLs in the listener's order, which is the order the
    /// shows' episodes play in; nil means every subscribed show and is never
    /// stored as an empty list.
    var podcastIDs: [String]?
    /// Never `.downloaded`: normalization moves it to `downloadedOnly`.
    var status: PodcastEpisodeFilter = .unplayed
    var downloadedOnly = false
    /// Inclusive lower bound.
    var minimumMinutes: Int?
    /// Exclusive upper bound.
    var maximumMinutes: Int?
    var maximumAgeDays: Int?
    /// Within each listed show, or across All Shows; only `sortOptions`.
    var sortOrder: PodcastEpisodeSortOrder = .oldestFirst
    /// True sorts listed shows' episodes together by `sortOrder`, ignoring
    /// show order; nil groups two or more listed shows show by show (All
    /// Shows and a single show always sort across), and false is never stored,
    /// so a grouped rule encodes as before. An older build ignores the key.
    var sortsAcrossShows: Bool?
    /// Nil means No Limit.
    var limit: Int?
    /// Episode IDs in the order the listener dragged them; nil means the
    /// rule's order, and is never stored as an empty list. An older build
    /// ignores the key and plays in `sortOrder`.
    var manualOrder: [String]?

    private enum CodingKeys: String, CodingKey {
        case version
        case podcastIDs
        case status
        case downloadedOnly
        case minimumMinutes
        case maximumMinutes
        case maximumAgeDays
        case sortOrder
        case sortsAcrossShows
        case limit
        case manualOrder
    }
}

// In an extension so the primary declaration keeps its memberwise initializer.
nonisolated extension PlaylistRule {
    /// Every key but `version` falls back to its property default, so `{"version":1}` stays
    /// readable.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .version)
        guard version == Self.currentVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .version,
                in: container,
                debugDescription: "Unsupported playlist rule version \(version)."
            )
        }

        self.init(
            version: version,
            podcastIDs: try container.decodeIfPresent([String].self, forKey: .podcastIDs),
            status: try container.decodeIfPresent(PodcastEpisodeFilter.self, forKey: .status) ?? .unplayed,
            downloadedOnly: try container.decodeIfPresent(Bool.self, forKey: .downloadedOnly) ?? false,
            minimumMinutes: try container.decodeIfPresent(Int.self, forKey: .minimumMinutes),
            maximumMinutes: try container.decodeIfPresent(Int.self, forKey: .maximumMinutes),
            maximumAgeDays: try container.decodeIfPresent(Int.self, forKey: .maximumAgeDays),
            sortOrder: try container.decodeIfPresent(PodcastEpisodeSortOrder.self, forKey: .sortOrder) ?? .oldestFirst,
            sortsAcrossShows: try container.decodeIfPresent(Bool.self, forKey: .sortsAcrossShows),
            limit: try container.decodeIfPresent(Int.self, forKey: .limit),
            manualOrder: try container.decodeIfPresent([String].self, forKey: .manualOrder)
        )
    }

    /// Nil for a missing, malformed or newer-version rule; never throws.
    static func decode(_ json: String?) -> PlaylistRule? {
        guard let json else {
            return nil
        }
        return (try? JSONDecoder().decode(PlaylistRule.self, from: Data(json.utf8)))?.normalized()
    }

    /// Sorted keys and unescaped slashes: the string is the evaluation memo
    /// key and the synced payload, so equal rules must encode identically.
    func encodedJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(self)
            return String(decoding: data, as: UTF8.self)
        } catch {
            fatalError("A playlist rule holds only strings, integers and enums and cannot fail to encode: \(error)")
        }
    }

    /// The canonical form: show and manual-order IDs deduplicated in their
    /// listed order, out-of-range numbers dropped, a sort outside
    /// `sortOptions` reset to Oldest First, a false `sortsAcrossShows` dropped,
    /// and the Downloaded filter moved to its own clause.
    func normalized() -> PlaylistRule {
        var rule = self
        if let podcastIDs {
            var seenIDs = Set<String>()
            let uniqueIDs = podcastIDs.filter { seenIDs.insert($0).inserted }
            rule.podcastIDs = uniqueIDs.isEmpty ? nil : uniqueIDs
        }
        if let manualOrder {
            var seenIDs = Set<String>()
            let uniqueIDs = manualOrder.filter { seenIDs.insert($0).inserted }
            rule.manualOrder = uniqueIDs.isEmpty ? nil : uniqueIDs
        }
        if !Self.sortOptions.contains(sortOrder) {
            rule.sortOrder = .oldestFirst
        }
        if sortsAcrossShows == false {
            rule.sortsAcrossShows = nil
        }
        if let limit, limit <= 0 {
            rule.limit = nil
        }
        if let minimumMinutes, minimumMinutes < 0 {
            rule.minimumMinutes = nil
        }
        if let maximumMinutes, maximumMinutes < 0 {
            rule.maximumMinutes = nil
        }
        if let maximumAgeDays, maximumAgeDays < 0 {
            rule.maximumAgeDays = nil
        }
        if status == .downloaded {
            rule.status = .all
            rule.downloadedOnly = true
        }
        return rule
    }

    /// The normalized rule with every listed show that `isMoved` matches
    /// replaced by `newPodcastID`, for a subscription that moved to a new
    /// feed URL; nil when the rule lists none of them.
    func replacingPodcastIDs(
        where isMoved: (String) -> Bool,
        with newPodcastID: String
    ) -> PlaylistRule? {
        guard let podcastIDs, podcastIDs.contains(where: isMoved) else {
            return nil
        }
        var rule = self
        rule.podcastIDs = podcastIDs.map { isMoved($0) ? newPodcastID : $0 }
        return rule.normalized()
    }

    /// The normalized rule with `oldEpisodeID` replaced by `newEpisodeID` in
    /// its manual order, for an episode whose identity moved; nil when the
    /// order does not list it. When the successor is already listed, the
    /// earlier of the two places is kept.
    func replacingManualOrderEpisodeID(_ oldEpisodeID: String, with newEpisodeID: String) -> PlaylistRule? {
        guard let manualOrder, manualOrder.contains(oldEpisodeID) else {
            return nil
        }
        var rule = self
        rule.manualOrder = manualOrder.map { $0 == oldEpisodeID ? newEpisodeID : $0 }
        return rule.normalized()
    }

    var readsProgress: Bool {
        status != .all
    }

    // MARK: - Titles

    var episodesTitle: String {
        guard downloadedOnly else {
            return status.title
        }
        return status == .all ? "Downloaded" : "\(status.title), Downloaded"
    }

    var episodesSystemImage: String {
        downloadedOnly && status == .all ? "arrow.down.circle" : status.systemImage
    }

    func showsTitle(subscribedPodcastIDs: Set<String>) -> String {
        guard let podcastIDs else {
            return "All Shows"
        }
        let count = podcastIDs.count(where: { subscribedPodcastIDs.contains($0) })
        guard count > 0 else {
            return "No Shows"
        }
        return String(AttributedString(localized: "^[\(count) Show](inflect: true)").characters)
    }

    var sortTitle: String {
        sortOrder.title
    }

    var lengthTitle: String {
        Self.lengthTitle(minimumMinutes: minimumMinutes, maximumMinutes: maximumMinutes)
    }

    var lengthAccessibilityTitle: String {
        Self.lengthAccessibilityTitle(minimumMinutes: minimumMinutes, maximumMinutes: maximumMinutes)
    }

    var ageTitle: String {
        Self.ageTitle(maximumAgeDays: maximumAgeDays)
    }

    var limitTitle: String {
        Self.limitTitle(limit: limit)
    }

    static func lengthTitle(minimumMinutes: Int?, maximumMinutes: Int?) -> String {
        switch (minimumMinutes, maximumMinutes) {
        case (nil, nil):
            "Any Length"
        case (nil, let maximum?):
            "Under \(shortMinutes(maximum))"
        case (let minimum?, nil):
            "Over \(shortMinutes(minimum))"
        case (let minimum?, let maximum?):
            minimum < 60 && maximum < 60
                ? "\(minimum)–\(maximum) min"
                : "\(shortMinutes(minimum))–\(shortMinutes(maximum))"
        }
    }

    static func lengthAccessibilityTitle(minimumMinutes: Int?, maximumMinutes: Int?) -> String {
        switch (minimumMinutes, maximumMinutes) {
        case (nil, nil):
            "Any Length"
        case (nil, let maximum?):
            "Under \(spokenMinutes(maximum))"
        case (let minimum?, nil):
            "Over \(spokenMinutes(minimum))"
        case (let minimum?, let maximum?):
            minimum < 60 && maximum < 60
                ? "\(minimum) to \(maximum) minutes"
                : "\(spokenMinutes(minimum)) to \(spokenMinutes(maximum))"
        }
    }

    static func ageTitle(maximumAgeDays: Int?) -> String {
        guard let maximumAgeDays else {
            return "Any Time"
        }
        guard maximumAgeDays != 365 else {
            return "Last Year"
        }
        let days = String(AttributedString(localized: "^[\(maximumAgeDays) day](inflect: true)").characters)
        return "Last \(days)"
    }

    static func limitTitle(limit: Int?) -> String {
        guard let limit else {
            return "No Limit"
        }
        return String(AttributedString(localized: "^[\(limit) episode](inflect: true)").characters)
    }

    private static func shortMinutes(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 {
            return "\(minutes) min"
        }
        if remainder == 0 {
            return "\(hours) hr"
        }
        return "\(hours) hr \(remainder) min"
    }

    private static func spokenMinutes(_ minutes: Int) -> String {
        PlaylistDurationFormat.spoken(TimeInterval(minutes) * 60)
    }
}
