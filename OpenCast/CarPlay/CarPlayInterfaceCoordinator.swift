import CarPlay
import Foundation
import Observation
import OpenCastPlayback
import os
import SwiftData
import SwiftUI

final class CarPlayInterfaceCoordinator {
    private static let logger = Logger(subsystem: "mk.lan.opencast", category: "CarPlay")

    private let appModel: OpenCastAppModel
    private let modelContext: ModelContext
    private let artworkPatcher = CarPlayArtworkPatcher()

    private var interfaceController: CPInterfaceController?
    private var templateNavigator: CarPlayTemplateNavigator?
    private var renderer = CarPlayTemplateRenderer(artworkSizing: .fallback)
    private var limits = CarPlayListLimits.fallback
    private var playlistsTemplate: CPListTemplate?
    private var libraryTemplate: CPListTemplate?
    private var downloadsTemplate: CPListTemplate?
    private var renderedSnapshots: CarPlayBrowseSnapshots?
    private var nowPlayingConfigurator: CarPlayNowPlayingConfigurator?
    private var observationTask: Task<Void, Never>?
    private var buttonStateTask: Task<Void, Never>?
    private var hydrationTask: Task<Void, Never>?
    private var pushedListTask: Task<Void, Never>?
    private var isHydrating = true

    init(appModel: OpenCastAppModel, modelContext: ModelContext) {
        self.appModel = appModel
        self.modelContext = modelContext
    }

    func start(interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        templateNavigator = CarPlayTemplateNavigator(interfaceController: interfaceController)
        limits = CarPlayListLimits(
            maximumItemCount: Int(CPListTemplate.maximumItemCount),
            maximumSectionCount: Int(CPListTemplate.maximumSectionCount)
        )
        renderer = CarPlayTemplateRenderer(
            artworkSizing: CarPlayArtworkSizing(
                pointSize: CPListItem.maximumImageSize,
                displayScale: interfaceController.carTraitCollection.displayScale
            )
        )

        let snapshots = makeSnapshots()
        interfaceController.setRootTemplate(
            makeTabBarTemplate(for: snapshots),
            animated: false,
            completion: nil
        )
        renderedSnapshots = snapshots
        startObserving()
        startNowPlayingConfiguration()
        startHydration()
    }

    func stop() {
        templateNavigator?.invalidate()
        templateNavigator = nil
        observationTask?.cancel()
        observationTask = nil
        buttonStateTask?.cancel()
        buttonStateTask = nil
        hydrationTask?.cancel()
        hydrationTask = nil
        pushedListTask?.cancel()
        pushedListTask = nil
        nowPlayingConfigurator?.tearDown()
        nowPlayingConfigurator = nil
        artworkPatcher.cancelAll()
        // Losing the car can be the last thing that happens before the process
        // goes away, so bank the current position now.
        appModel.flushPlaybackProgress(modelContext: modelContext, refreshObservableProgress: false)
        interfaceController = nil
        playlistsTemplate = nil
        libraryTemplate = nil
        downloadsTemplate = nil
        renderedSnapshots = nil
    }

    private func makeTabBarTemplate(for snapshots: CarPlayBrowseSnapshots) -> CPTabBarTemplate {
        let playlists = makeTabTemplate(
            for: snapshots.playlists,
            tabTitle: "Playlists",
            tabSystemImageName: PlaylistRowView.symbolName,
            scope: .playlists
        )
        let library = makeTabTemplate(
            for: snapshots.library,
            tabTitle: "Library",
            tabSystemImageName: "books.vertical",
            scope: .library
        )
        let downloads = makeTabTemplate(
            for: snapshots.downloads,
            tabTitle: "Downloads",
            tabSystemImageName: "arrow.down.circle",
            scope: .downloads
        )
        playlistsTemplate = playlists
        libraryTemplate = library
        downloadsTemplate = downloads

        // Staying inside the tab cap keeps the system Now Playing button visible,
        // which is the driver's other way back to what is playing.
        let templates = [playlists, library, downloads].prefix(max(CPTabBarTemplate.maximumTabCount, 1))
        return CPTabBarTemplate(templates: Array(templates))
    }

    private func makeTabTemplate(
        for snapshot: CarPlayBrowseSnapshot,
        tabTitle: String,
        tabSystemImageName: String,
        scope: CarPlayArtworkPatcher.Scope
    ) -> CPListTemplate {
        let rendered = renderer.makeTemplate(for: snapshot) { [weak self] row in
            self?.handleSelection(of: row, in: snapshot, returnsToNowPlaying: false)
        }
        rendered.template.tabTitle = tabTitle
        rendered.template.tabImage = UIImage(systemName: tabSystemImageName)
        patch(rendered.artworkTargets, scope: scope)
        return rendered.template
    }

    private func startObserving() {
        let appModel = appModel
        let limits = limits
        observationTask = Task { [weak self] in
            let snapshots = Observations { [weak self] in
                Self.makeSnapshots(
                    appModel: appModel,
                    limits: limits,
                    isHydrating: self?.isHydrating ?? false
                )
            }
            for await snapshots in snapshots {
                guard let self else {
                    return
                }
                apply(snapshots)
            }
        }
    }

    /// Configured at connect: the system can present the shared Now Playing template at any
    /// time, even before the driver taps a row.
    private func startNowPlayingConfiguration() {
        let configurator = CarPlayNowPlayingConfigurator(actions: makeNowPlayingActions())
        nowPlayingConfigurator = configurator
        configurator.start(with: makeButtonState())
        startObservingButtonState()
    }

    /// A loop of its own, apart from the browse lists'. It must read no per-second state.
    private func startObservingButtonState() {
        let appModel = appModel
        buttonStateTask = Task { [weak self] in
            let states = Observations { Self.makeButtonState(appModel: appModel) }
            for await state in states {
                guard let self else {
                    return
                }
                nowPlayingConfigurator?.apply(state)
            }
        }
    }

    private func makeNowPlayingActions() -> CarPlayNowPlayingActions {
        CarPlayNowPlayingActions(
            cycleRate: { [weak self] in self?.cycleRate() },
            toggleVoiceBoost: { [weak self] in self?.toggleVoiceBoost() },
            showCurrentShow: { [weak self] in self?.pushCurrentShow() }
        )
    }

    private func makeButtonState() -> CarPlayNowPlayingButtonState {
        Self.makeButtonState(appModel: appModel)
    }

    private static func makeButtonState(appModel: OpenCastAppModel) -> CarPlayNowPlayingButtonState {
        let playback = appModel.playback
        let playbackSettings = appModel.playbackSettings
        let currentEpisode = playback.currentEpisode

        return CarPlayNowPlayingModelBuilder.buttonState(
            rate: playback.rate,
            hasLoadedEpisode: currentEpisode != nil,
            isCurrentShowSubscribed: currentEpisode.map { episode in
                appModel.library.isActivelySubscribed(to: episode.podcastID.rawValue)
            } ?? false,
            isVoiceBoostEnabled: playbackSettings.isVoiceBoostEnabled,
            canChangeVoiceBoost: playbackSettings.canChangeCurrentEpisodeVoiceBoost
        )
    }

    private func cycleRate() {
        appModel.cyclePlaybackRate(modelContext: modelContext)
    }

    private func toggleVoiceBoost() {
        guard let episode = appModel.playback.currentEpisode else {
            return
        }

        appModel.setVoiceBoostEnabled(
            !appModel.playbackSettings.isVoiceBoostEnabled,
            forEpisodeID: episode.id.rawValue,
            podcastID: episode.podcastID.rawValue,
            modelContext: modelContext
        )
    }

    /// The car can be the first surface the app opens on, so hydration runs here too. The final
    /// flag flip is not observable state, so it needs its own render.
    private func startHydration() {
        hydrationTask = Task { [weak self] in
            guard let appModel = self?.appModel, let modelContext = self?.modelContext else {
                return
            }

            await appModel.ensureCarPlaySurfaceHydratedAndRefreshed(modelContext: modelContext)
            guard let self, !Task.isCancelled else {
                return
            }

            isHydrating = false
            apply(makeSnapshots())
        }
    }

    private func makeSnapshots() -> CarPlayBrowseSnapshots {
        Self.makeSnapshots(appModel: appModel, limits: limits, isHydrating: isHydrating)
    }

    /// `state` is published only on real transitions, not per position tick, so
    /// reading it costs nothing per second.
    private static func nowPlayingState(appModel: OpenCastAppModel) -> CarPlayNowPlayingState {
        CarPlayNowPlayingState(
            episodeID: appModel.playback.currentEpisode?.id.rawValue,
            isPlaying: appModel.playback.state == .playing
        )
    }

    private static func makeSnapshots(
        appModel: OpenCastAppModel,
        limits: CarPlayListLimits,
        isHydrating: Bool
    ) -> CarPlayBrowseSnapshots {
        let library = appModel.library
        let downloadRecords = appModel.downloads.records
        let currentEpisode = appModel.playback.currentEpisode
        let nowPlaying = nowPlayingState(appModel: appModel)
        let isLoading = isHydrating || library.state == .loading

        return CarPlayBrowseSnapshots(
            playlists: CarPlayBrowseModelBuilder.playlists(
                appModel.playlists.playlists,
                // Playlists publish before the library they count over.
                episodeCount: { appModel.playlistDisplayedEpisodeCount(for: $0) },
                currentEpisode: currentEpisode,
                downloadRecords: downloadRecords,
                nowPlaying: nowPlaying,
                isLoading: isLoading,
                limits: limits
            ),
            library: CarPlayBrowseModelBuilder.library(
                subscriptions: library.subscriptions,
                library: library,
                isLoading: isLoading,
                limits: limits
            ),
            downloads: CarPlayBrowseModelBuilder.downloads(
                records: downloadRecords,
                library: library,
                nowPlaying: nowPlaying,
                isLoading: isLoading,
                limits: limits
            )
        )
    }

    private func apply(_ snapshots: CarPlayBrowseSnapshots) {
        guard interfaceController != nil, renderedSnapshots != snapshots else {
            return
        }

        if let playlistsTemplate, renderedSnapshots?.playlists != snapshots.playlists {
            patch(update(playlistsTemplate, with: snapshots.playlists), scope: .playlists)
        }
        if let libraryTemplate, renderedSnapshots?.library != snapshots.library {
            patch(update(libraryTemplate, with: snapshots.library), scope: .library)
        }
        if let downloadsTemplate, renderedSnapshots?.downloads != snapshots.downloads {
            patch(update(downloadsTemplate, with: snapshots.downloads), scope: .downloads)
        }
        renderedSnapshots = snapshots
    }

    private func patch(_ targets: [CarPlayArtworkTarget], scope: CarPlayArtworkPatcher.Scope) {
        artworkPatcher.patch(targets, sizing: renderer.artworkSizing, scope: scope)
    }

    private func update(
        _ template: CPListTemplate,
        with snapshot: CarPlayBrowseSnapshot,
        returnsToNowPlaying: Bool = false
    ) -> [CarPlayArtworkTarget] {
        renderer.update(template, with: snapshot) { [weak self] row in
            self?.handleSelection(of: row, in: snapshot, returnsToNowPlaying: returnsToNowPlaying)
        }
    }

    private func handleSelection(
        of row: CarPlayListRow,
        in snapshot: CarPlayBrowseSnapshot,
        returnsToNowPlaying: Bool
    ) {
        switch row {
        case .episode(let episodeRow):
            play(episodeRow, returnsToNowPlaying: returnsToNowPlaying)
        case .podcast(let podcastRow):
            pushEpisodes(for: podcastRow)
        case .playlist(let playlistRow):
            pushPlaylistEpisodes(for: playlistRow)
        case .showMore:
            pushContinuation(snapshot.continuation)
        }
    }

    private func play(_ row: CarPlayEpisodeRow, returnsToNowPlaying: Bool) {
        let playback = appModel.playback
        if playback.currentEpisode?.id.rawValue == row.episodeID {
            if playback.state != .playing {
                playback.play()
            }
            showNowPlaying(returningToIt: returnsToNowPlaying)
            return
        }

        if let playlistID = row.sourcePlaylistID {
            if !appModel.playPlaylistEpisode(row.episodeID, in: playlistID, presentsNowPlaying: false, modelContext: modelContext),
               playback.currentEpisode?.id.rawValue != row.episodeID {
                // A false return after the start succeeded means the pour failed;
                // audio is playing, so the car goes to it instead of an alert.
                presentPlaybackFailure()
                return
            }
            showNowPlaying(returningToIt: returnsToNowPlaying)
            return
        }

        guard let episode = appModel.episodeSnapshot(for: row.episodeID) else {
            presentPlaybackFailure()
            return
        }

        do {
            try appModel.playEpisode(episode, presentsNowPlaying: false, modelContext: modelContext)
            showNowPlaying(returningToIt: returnsToNowPlaying)
        } catch {
            presentPlaybackFailure()
        }
    }

    private func pushEpisodes(for row: CarPlayPodcastRow) {
        let appModel = appModel
        let limits = limits
        pushLoadingList {
            Self.showSnapshot(podcastID: row.feedURL, title: row.title, appModel: appModel, limits: limits)
        }
    }

    private func pushPlaylistEpisodes(for row: CarPlayPlaylistRow) {
        let appModel = appModel
        let limits = limits
        pushLoadingList {
            Self.playlistSnapshot(for: row, appModel: appModel, limits: limits)
        }
    }

    private func pushCurrentShow() {
        let appModel = appModel
        let limits = limits.withoutContinuation
        guard let episode = appModel.playback.currentEpisode else {
            return
        }

        pushLoadingList(returnsToNowPlaying: true) {
            Self.showSnapshot(
                podcastID: episode.podcastID.rawValue,
                title: episode.podcastTitle,
                appModel: appModel,
                limits: limits
            )
        }
    }

    static func showSnapshot(
        podcastID: String,
        title: String,
        appModel: OpenCastAppModel,
        limits: CarPlayListLimits
    ) -> CarPlayBrowseSnapshot {
        CarPlayBrowseModelBuilder.episodes(
            forPodcastID: podcastID,
            title: title,
            library: appModel.library,
            downloadRecords: appModel.downloads.records,
            episodeListSettings: appModel.podcastEpisodeListSettings,
            nowPlaying: nowPlayingState(appModel: appModel),
            isLoading: !appModel.coreStoresHydrated,
            limits: limits
        )
    }

    static func playlistSnapshot(
        for row: CarPlayPlaylistRow,
        appModel: OpenCastAppModel,
        limits: CarPlayListLimits
    ) -> CarPlayBrowseSnapshot {
        // Nil when the phone deleted the playlist after this list was pushed:
        // an empty list reads better than an alert about an episode.
        let episodes = appModel.playlist(row.playlistID).map { appModel.smartPlaylistEvaluation(for: $0).episodes } ?? []
        return CarPlayBrowseModelBuilder.playlistEpisodes(
            playlistID: row.playlistID,
            title: row.title,
            episodes: episodes,
            library: appModel.library,
            downloadRecords: appModel.downloads.records,
            nowPlaying: nowPlayingState(appModel: appModel),
            isLoading: !appModel.coreStoresHydrated,
            limits: limits
        )
    }

    /// A list tapped before the stores load fills in place once they have. The template is
    /// held weakly: once the driver leaves the list there is nothing to update.
    private func pushLoadingList(
        returnsToNowPlaying: Bool = false,
        makeSnapshot: @escaping @MainActor () -> CarPlayBrowseSnapshot
    ) {
        let appModel = appModel
        pushedListTask?.cancel()
        pushedListTask = nil
        let snapshot = makeSnapshot()
        guard let template = push(snapshot, returnsToNowPlaying: returnsToNowPlaying),
              !appModel.coreStoresHydrated
        else {
            return
        }

        pushedListTask = Task { [weak self, weak template] in
            await Self.refreshUntilLoaded(snapshot, appModel: appModel, makeSnapshot: makeSnapshot) { snapshot in
                guard let self, let template, self.interfaceController != nil else {
                    return
                }
                self.patch(
                    self.update(template, with: snapshot, returnsToNowPlaying: returnsToNowPlaying),
                    scope: .pushed
                )
            }
        }
    }

    static func refreshUntilLoaded(
        _ initial: CarPlayBrowseSnapshot,
        appModel: OpenCastAppModel,
        makeSnapshot: @escaping @MainActor () -> CarPlayBrowseSnapshot,
        apply: (CarPlayBrowseSnapshot) -> Void
    ) async {
        var rendered = initial
        for await (snapshot, isLoaded) in Observations({ (makeSnapshot(), appModel.coreStoresHydrated) }) {
            guard !Task.isCancelled else {
                return
            }
            if snapshot != rendered {
                apply(snapshot)
                rendered = snapshot
            }
            if isLoaded {
                return
            }
        }
    }

    private func pushContinuation(_ continuation: CarPlayListContinuation?) {
        guard let continuation else {
            return
        }

        push(continuation.snapshot)
    }

    @discardableResult
    private func push(_ snapshot: CarPlayBrowseSnapshot, returnsToNowPlaying: Bool = false) -> CPListTemplate? {
        push(snapshot, returnsToNowPlaying: returnsToNowPlaying) { [weak self] row in
            self?.handleSelection(
                of: row,
                in: snapshot,
                returnsToNowPlaying: returnsToNowPlaying
            )
        }
    }

    private func push(
        _ snapshot: CarPlayBrowseSnapshot,
        returnsToNowPlaying: Bool = false,
        onSelect: @escaping (CarPlayListRow) -> Void
    ) -> CPListTemplate? {
        guard let interfaceController else {
            return nil
        }

        let rendered = renderer.makeTemplate(for: snapshot, onSelect: onSelect)
        let completion: CarPlayTemplateNavigator.Completion = { didPush, error in
            Self.logTemplateFailure("push list", didSucceed: didPush, error: error)
        }
        if returnsToNowPlaying {
            templateNavigator?.pushNowPlayingList(rendered.template, completion: completion)
        } else {
            interfaceController.pushTemplate(rendered.template, animated: true, completion: completion)
        }
        artworkPatcher.patch(rendered.artworkTargets, sizing: renderer.artworkSizing, scope: .pushed)
        return rendered.template
    }

    /// A list pushed from Now Playing sits right on top of it, so playing a row pops back to it
    /// rather than pushing a second Now Playing past the template ceiling.
    private func showNowPlaying(returningToIt: Bool) {
        guard returningToIt else {
            pushNowPlaying()
            return
        }

        interfaceController?.pop(to: CPNowPlayingTemplate.shared, animated: true) { didPop, error in
            Self.logTemplateFailure("pop to now playing", didSucceed: didPop, error: error)
        }
    }

    private func pushNowPlaying() {
        guard let interfaceController,
              !(interfaceController.topTemplate is CPNowPlayingTemplate)
        else {
            return
        }

        interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true) { didPush, error in
            Self.logTemplateFailure("push now playing", didSucceed: didPush, error: error)
        }
    }

    /// CarPlay throws when a template operation fails with no completion handler. Logs carry
    /// no listening history: an error's message can quote a show title, so only its domain
    /// and code are logged.
    private static func logTemplateFailure(
        _ operation: StaticString,
        didSucceed: Bool,
        error: (any Error)?
    ) {
        guard !didSucceed else {
            return
        }

        let failure = error.map { $0 as NSError }
        logger.error(
            "CarPlay \(operation) failed: \(failure?.domain ?? "unknown", privacy: .public) \(failure?.code ?? 0)"
        )
    }

    private func presentPlaybackFailure() {
        guard let interfaceController else {
            return
        }

        let dismiss = CPAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
        }
        interfaceController.presentTemplate(
            CPAlertTemplate(titleVariants: ["Couldn't play this episode", "Couldn't play"], actions: [dismiss]),
            animated: true
        ) { didPresent, error in
            Self.logTemplateFailure("present playback failure", didSucceed: didPresent, error: error)
        }
    }
}
