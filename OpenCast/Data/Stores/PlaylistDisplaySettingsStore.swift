import Foundation
import Observation
import SwiftData

/// Every load and save uses its own short-lived context: a failed save is discarded with it
/// instead of lingering for a later unrelated save to commit, and a save never flushes another
/// context's pending synced edits.
@Observable
final class PlaylistDisplaySettingsStore {
    static let sortOrderPreferenceKey = "playlists.sortOrder"
    /// Stored only while on; absent means new playlists group show by show.
    static let newPlaylistsSortAcrossShowsPreferenceKey = "playlists.newPlaylistsSortAcrossShows"

    private(set) var sortOrder = PlaylistSortOrder.recentlyUpdated
    /// Whether a new playlist starts with `PlaylistRule.sortsAcrossShows` set.
    private(set) var newPlaylistsSortAcrossShows = false
    private(set) var lastErrorMessage: String?

    @ObservationIgnored private let save: (ModelContext) throws -> Void

    init(save: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        self.save = save
    }

    func load(modelContext: ModelContext) {
        let context = ModelContext(modelContext.container)
        do {
            sortOrder = try storedValue(forKey: Self.sortOrderPreferenceKey, context: context)
                .flatMap(PlaylistSortOrder.init(rawValue:)) ?? .recentlyUpdated
            newPlaylistsSortAcrossShows = try storedValue(
                forKey: Self.newPlaylistsSortAcrossShowsPreferenceKey,
                context: context
            ) == "true"
            lastErrorMessage = nil
        } catch {
            sortOrder = .recentlyUpdated
            newPlaylistsSortAcrossShows = false
            lastErrorMessage = "Unable to load playlist settings: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func setSortOrder(_ sortOrder: PlaylistSortOrder, modelContext: ModelContext) -> Bool {
        guard self.sortOrder != sortOrder else {
            return true
        }
        guard persist(
            sortOrder.rawValue,
            forKey: Self.sortOrderPreferenceKey,
            modelContext: modelContext,
            failureDescription: "Unable to update playlist sort order"
        ) else {
            return false
        }

        self.sortOrder = sortOrder
        return true
    }

    @discardableResult
    func setNewPlaylistsSortAcrossShows(_ sortsAcrossShows: Bool, modelContext: ModelContext) -> Bool {
        guard newPlaylistsSortAcrossShows != sortsAcrossShows else {
            return true
        }
        guard persist(
            sortsAcrossShows ? "true" : nil,
            forKey: Self.newPlaylistsSortAcrossShowsPreferenceKey,
            modelContext: modelContext,
            failureDescription: "Unable to update the new playlist order"
        ) else {
            return false
        }

        newPlaylistsSortAcrossShows = sortsAcrossShows
        return true
    }

    /// The rule a new playlist starts with.
    var newPlaylistRule: PlaylistRule {
        var rule = PlaylistRule.default
        rule.sortsAcrossShows = newPlaylistsSortAcrossShows ? true : nil
        return rule
    }

    func clearLastError() {
        lastErrorMessage = nil
    }

    private func persist(
        _ value: String?,
        forKey key: String,
        modelContext: ModelContext,
        failureDescription: String
    ) -> Bool {
        let context = ModelContext(modelContext.container)
        context.autosaveEnabled = false
        do {
            if let value {
                try LocalPreferenceRecord.upsert(key: key, value: value, modelContext: context)
            } else {
                try LocalPreferenceRecord.deletePreferences(forKey: key, modelContext: context)
            }
            try save(context)
            lastErrorMessage = nil
            return true
        } catch {
            lastErrorMessage = "\(failureDescription): \(error.localizedDescription)"
            return false
        }
    }

    private func storedValue(forKey key: String, context: ModelContext) throws -> String? {
        try LocalPreferenceRecord.preference(forKey: key, modelContext: context)?.value
    }
}
