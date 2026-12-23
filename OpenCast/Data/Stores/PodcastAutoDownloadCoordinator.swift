import Foundation
import SwiftData

/// Download New Episodes. Each enabled show keeps a watermark: episodes
/// released after it are candidates, and a pass downloads the newest of
/// them, at most the show's Keep Downloaded limit (or
/// `unlimitedBatchCap` with No Limit), then moves the watermark to the
/// newest release, so skipped older episodes are never downloaded later.
/// Any existing download record blocks an episode: a failed or deleted
/// automatic download is not retried. Passes run in the foreground, after
/// refreshes and on activation; the one background pass is a new-episode
/// push's wake (`runWakePass`).
final class PodcastAutoDownloadCoordinator {
    static let unlimitedBatchCap = 3

    private let library: LibraryStore
    private let downloads: DownloadStore
    private let settings: DownloadSettingsStore
    private let currentNetworkPath: () async -> NetworkPathSnapshot
    private let now: () -> Date
    private var passTask: Task<Void, Never>?
    private var passGeneration = 0
    private var rerunRequested = false
    // Live per-scene activity: a caller deciding across awaits whether its scene is active can act
    // on a stale answer. Passes run while any scene is active.
    private var sceneActivity: [UUID: Bool] = [:]
    private var hasRegisteredScene = false

    init(
        library: LibraryStore,
        downloads: DownloadStore,
        settings: DownloadSettingsStore,
        currentNetworkPath: @escaping () async -> NetworkPathSnapshot = NetworkPathObserver.currentPath,
        now: @escaping () -> Date = { .now }
    ) {
        self.library = library
        self.downloads = downloads
        self.settings = settings
        self.currentNetworkPath = currentNetworkPath
        self.now = now
    }

    @discardableResult
    func enableAutoDownload(forPodcastID podcastID: String, modelContext: ModelContext) -> Bool {
        guard !settings.autoDownloadsNewEpisodes(forPodcastID: podcastID) else {
            return true
        }
        guard settings.setAutoDownloadsNewEpisodes(
            true,
            forPodcastID: podcastID,
            watermark: initialWatermark(forPodcastID: podcastID),
            modelContext: modelContext
        ) else {
            return false
        }

        schedulePass(modelContext: modelContext)
        return true
    }

    func schedulePass(modelContext: ModelContext) {
        guard isForeground else {
            return
        }
        guard passTask == nil else {
            rerunRequested = true
            return
        }

        passGeneration += 1
        let generation = passGeneration
        passTask = Task { [weak self] in
            await self?.runScheduledPasses(generation: generation, modelContext: modelContext)
            guard let self, passGeneration == generation else {
                return
            }
            passTask = nil
        }
    }

    func runPass(modelContext: ModelContext) async {
        schedulePass(modelContext: modelContext)
        await passTask?.value
    }

    /// A new-episode push woke the app: one pass outside the foreground gate,
    /// so its downloads start on the background session before iOS suspends
    /// the app. Joins a pass already running instead of starting another,
    /// asking it to run once more: it may have read the library before this
    /// wake's refresh landed. Like a scheduled pass, it honors requests made
    /// while it runs.
    func runWakePass(modelContext: ModelContext) async {
        if let passTask {
            rerunRequested = true
            await passTask.value
            return
        }
        passGeneration += 1
        let generation = passGeneration
        let task = Task { [weak self] in
            guard let self else {
                return
            }
            await runScheduledPasses(generation: generation, modelContext: modelContext)
        }
        passTask = task
        await task.value
        if passGeneration == generation {
            passTask = nil
        }
    }

    /// Open while any root scene is active, and before any scene reports
    /// (callers without one, such as tests).
    var isForeground: Bool {
        hasRegisteredScene ? sceneActivity.values.contains(true) : true
    }

    /// Unlike `isForeground`, false until a scene reports: a background launch has none.
    var hasActiveScene: Bool {
        sceneActivity.values.contains(true)
    }

    func setScene(_ sceneID: UUID, isActive: Bool) {
        let wasForeground = isForeground
        hasRegisteredScene = true
        sceneActivity[sceneID] = isActive
        suspendIfLeftForeground(wasForeground)
    }

    func removeScene(_ sceneID: UUID) {
        let wasForeground = isForeground
        sceneActivity[sceneID] = nil
        suspendIfLeftForeground(wasForeground)
    }

    private func suspendIfLeftForeground(_ wasForeground: Bool) {
        if wasForeground, !isForeground {
            cancelPendingWork()
        }
    }

    /// A pass cancelled at its network check leaves every watermark in place, so the next pass
    /// picks the same episodes up.
    func cancelPendingWork() {
        passGeneration += 1
        passTask?.cancel()
        passTask = nil
        rerunRequested = false
    }

    /// A cancelled or superseded pass stops before touching the shared
    /// rerun flag, a watermark or a download.
    private func runScheduledPasses(generation: Int, modelContext: ModelContext) async {
        while isCurrent(generation) {
            rerunRequested = false
            await runPassOnce(generation: generation, modelContext: modelContext)
            guard rerunRequested else {
                return
            }
        }
    }

    private func isCurrent(_ generation: Int) -> Bool {
        !Task.isCancelled && passGeneration == generation
    }

    private func runPassOnce(generation: Int, modelContext: ModelContext) async {
        var hasCandidates = false
        let asOf = now()
        for podcastID in enabledPodcastIDs() {
            guard let watermark = settings.autoDownloadWatermark(forPodcastID: podcastID) else {
                // A missing watermark row heals at the newest release with
                // nothing downloaded.
                if let newest = library.newestReleasedEpisode(forPodcastID: podcastID, asOf: asOf)?.publishedAt {
                    settings.setAutoDownloadWatermark(newest, forPodcastID: podcastID, modelContext: modelContext)
                }
                continue
            }
            let released = library.releasedEpisodes(forPodcastID: podcastID, publishedAfter: watermark, asOf: asOf)
            if candidates(in: released).isEmpty {
                // Releases already downloaded by hand still move the
                // watermark, so deleting one later can't bring it back.
                advanceWatermark(forPodcastID: podcastID, past: released, modelContext: modelContext)
            } else {
                hasCandidates = true
            }
        }
        guard hasCandidates else {
            return
        }

        if settings.autoDownloadsRequireWiFi {
            let path = await currentNetworkPath()
            guard isCurrent(generation), path.allowsAutomaticDownloads else {
                return
            }
        }

        // Settings, the library and download records may have moved during
        // the network check; everything below is recomputed and runs in one
        // synchronous stretch, so each watermark moves with its starts.
        let startAsOf = now()
        for podcastID in enabledPodcastIDs() {
            guard let watermark = settings.autoDownloadWatermark(forPodcastID: podcastID) else {
                continue
            }
            let released = library.releasedEpisodes(forPodcastID: podcastID, publishedAfter: watermark, asOf: startAsOf)
            let batchCap = settings.resolvedKeepLimit(forPodcastID: podcastID).maximumCount ?? Self.unlimitedBatchCap
            for episode in candidates(in: released).prefix(batchCap) {
                // A false leaves a failed record and the store's error
                // message; the record keeps later passes from retrying.
                downloads.startDownload(
                    for: episode,
                    requiresUnmeteredNetwork: settings.autoDownloadsRequireWiFi,
                    modelContext: modelContext
                )
            }
            advanceWatermark(forPodcastID: podcastID, past: released, modelContext: modelContext)
        }
    }

    private func enabledPodcastIDs() -> [String] {
        settings.autoDownloadPodcastIDs.intersection(library.activePodcastIDs).sorted()
    }

    /// A release already played (here or on another device) is skipped but
    /// still moves the watermark, like one downloaded by hand.
    private func candidates(in released: [EpisodeListItemSnapshot]) -> [EpisodeListItemSnapshot] {
        released.filter {
            $0.audioURL != nil
                && downloads.record(for: $0.episodeID) == nil
                && !library.progressSummary(for: $0).isCompleted
        }
    }

    private func advanceWatermark(
        forPodcastID podcastID: String,
        past released: [EpisodeListItemSnapshot],
        modelContext: ModelContext
    ) {
        guard let newest = released.first?.publishedAt else {
            return
        }
        settings.setAutoDownloadWatermark(newest, forPodcastID: podcastID, modelContext: modelContext)
    }

    /// The newest release date strictly older than the newest release, so
    /// every episode sharing the newest timestamp is a candidate.
    private func initialWatermark(forPodcastID podcastID: String) -> Date {
        let asOf = now()
        guard let newest = library.newestReleasedEpisode(forPodcastID: podcastID, asOf: asOf)?.publishedAt else {
            return .distantPast
        }
        return library.releasedEpisodes(forPodcastID: podcastID, publishedAfter: .distantPast, asOf: asOf)
            .lazy
            .compactMap(\.publishedAt)
            .first { $0 < newest } ?? .distantPast
    }
}
