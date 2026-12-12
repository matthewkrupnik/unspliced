import SwiftData
import SwiftUI

/// The Library: every playlist, then the shows, as a list or as a grid
/// of tiles. New playlists open through `onOpenPlaylist` once
/// their New Playlist sheet has dismissed, so their rules can be set.
struct LibraryView: View {
    @Environment(OpenCastAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.librarySidebar) private var sidebar
    @State private var sampleSubscriptionErrorMessage: String?
    @State private var isSubscribingSample = false
    @State private var namePromptRequest: PlaylistNamePromptRequest?
    @State private var isShowingNewPlaylist = false
    @State private var pendingOpenPlaylistID: String?
    /// Bumped each time the Library reappears, so a drain that finished
    /// while something was pushed still shows its brief finished state.
    @State private var adDetectionIndicatorAppearance = 0
    @State private var notesCount: Int?
    @State private var isChoosingOPMLFile = false
    @State private var opmlFileErrorMessage: String?

    let onSearchForPodcasts: () -> Void
    let onAddByFeedURL: () -> Void
    let onImportOPMLFile: (URL) -> Void
    let onOpenPlaylist: (String) -> Void
    let onOpenAdDetectionQueue: () -> Void
    let onOpenNotes: () -> Void

    private var displaySettings: LibraryDisplaySettingsStore {
        appModel.libraryDisplaySettings
    }

    private var layout: LibraryLayout {
        displaySettings.layout.resolved(isRegularWidth: horizontalSizeClass == .regular)
    }

    /// The split sidebar's selection, which its `NavigationLink(value:)`
    /// rows set.
    private var selection: Binding<AppRoute?> {
        sidebar?.selection ?? .constant(nil)
    }

    var body: some View {
        // Sorting reads release dates, never progress, so playback cannot
        // reorder the Library.
        let subscriptions = displaySettings.sortOrder.sorted(
            appModel.library.subscriptions,
            latestReleaseDate: appModel.library.latestReleasedEpisodeDate(forPodcastID:)
        )

        content(subscriptions: subscriptions)
            .animation(reduceMotion ? nil : .default, value: appModel.library.state)
            .animation(reduceMotion ? nil : .default, value: subscriptions.map(\.feedURL))
            .animation(reduceMotion ? nil : .default, value: appModel.playlists.playlists.map(\.id))
            .animation(reduceMotion ? nil : .default, value: layout)
            .animation(reduceMotion ? nil : .default, value: appModel.library.lastRefreshWasOffline)
            .safeAreaInset(edge: .top, spacing: 0) {
                SettingsErrorBanner(message: displaySettings.lastErrorMessage)
            }
            .navigationTitle("Library")
            .toolbarMinimizationBehavior(.onScrollDown, for: .navigationBar)
            .refreshable {
                await appModel.library.refreshAll(modelContext: modelContext)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AdDetectionQueueToolbarStatus(onOpen: onOpenAdDetectionQueue)
                        .id(adDetectionIndicatorAppearance)
                }

                if !subscriptions.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        LibraryViewOptionsMenu(resolvedLayout: layout)
                    }
                    .visibilityPriority(.low)
                }

                ToolbarItem(placement: .topBarPinnedTrailing) {
                    Menu {
                        Button("Search for Podcasts", systemImage: "magnifyingglass", action: onSearchForPodcasts)
                            .accessibilityIdentifier("Search for Podcasts")
                        Button("Add by Feed URL…", systemImage: "dot.radiowaves.up.forward", action: onAddByFeedURL)
                            .accessibilityIdentifier("Add by Feed URL")
                        Button("Import OPML File…", systemImage: "square.and.arrow.down", action: chooseOPMLFile)
                            .accessibilityIdentifier("Import OPML File")
                        Divider()
                        Button("New Playlist…", systemImage: "text.badge.plus", action: promptNewPlaylist)
                            .accessibilityIdentifier("New Playlist")
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
            .playlistNamePrompt($namePromptRequest, onCommit: commitPlaylistName)
            .sheet(isPresented: $isShowingNewPlaylist) {
                NewPlaylistSheet(initialTint: appModel.playlists.nextTint, onCreate: createPlaylist)
            }
            .fileImporter(
                isPresented: $isChoosingOPMLFile,
                allowedContentTypes: OPMLFileDocument.readableContentTypes,
                allowsMultipleSelection: false,
                onCompletion: importOPMLFile
            )
            .alert("Couldn’t Open the File", item: $opmlFileErrorMessage) { _ in
            } message: { message in
                Text(message)
            }
            .onChange(of: isShowingNewPlaylist) {
                openPendingPlaylistAfterSheet()
            }
            .onChange(of: pendingOpenPlaylistID) {
                openPendingPlaylistAfterSheet()
            }
            .onAppear {
                appModel.library.advanceNewEpisodeReferenceDate()
                adDetectionIndicatorAppearance += 1
            }
            .onChange(of: scenePhase) { _, scenePhase in
                if scenePhase == .active {
                    appModel.library.advanceNewEpisodeReferenceDate()
                }
            }
            .task(id: notesCountKey) {
                loadNotesCount()
            }
    }

    @ViewBuilder
    private func content(subscriptions: [SubscriptionRecord]) -> some View {
        switch appModel.library.state {
        case .loading where subscriptions.isEmpty:
            List(selection: selection) {
                // Loaded before the library, so they draw at once.
                playlistsSection
                ProgressView()
            }
        case .failed(let message) where subscriptions.isEmpty:
            List {
                ContentUnavailableView(
                    "Library Unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            }
        default:
            if subscriptions.isEmpty {
                List(selection: selection) {
                    // Playlists outlive their shows, so they stay while
                    // there are no shows.
                    playlistsSection
                    // Notes keeps its row here only while it holds a note.
                    notesSection(showsWithoutNotes: false)

                    LibraryEmptyStateView(
                        syncActivity: appModel.syncStatus.libraryActivity,
                        isSubscribingSample: isSubscribingSample,
                        sampleSubscriptionErrorMessage: sampleSubscriptionErrorMessage,
                        onSearchForPodcasts: onSearchForPodcasts,
                        onSubscribeSample: subscribeToSample
                    )
                }
            } else if layout == .grid {
                LibrarySubscriptionGridView(
                    subscriptions: subscriptions,
                    showsNewEpisodeCount: displaySettings.showsNewEpisodeBadges
                ) { metrics in
                    if appModel.library.lastRefreshWasOffline {
                        LibraryOfflineNotice()
                    }
                    playlistsGridHeader(metrics: metrics)
                    if notesCount != nil {
                        notesRow
                            .padding(.vertical, 8)
                    }
                    if !appModel.playlists.playlists.isEmpty {
                        sectionTitle("Shows")
                    }
                }
                .transition(.opacity)
            } else {
                List(selection: selection) {
                    offlineNoticeSection

                    playlistsSection

                    notesSection(showsWithoutNotes: true)

                    Section {
                        ForEach(subscriptions) { subscription in
                            LibrarySubscriptionRowView(
                                subscription: subscription,
                                showsNewEpisodeCount: displaySettings.showsNewEpisodeBadges
                            )
                        }
                    } header: {
                        Text("Shows")
                    }
                }
                .listSectionSpacing(12)
                .accessibilityIdentifier("Library List")
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var offlineNoticeSection: some View {
        if appModel.library.lastRefreshWasOffline {
            Section {
                LibraryOfflineNotice()
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder
    private var playlistsSection: some View {
        let playlists = appModel.playlists.playlists
        if !playlists.isEmpty {
            Section {
                ForEach(playlists) { summary in
                    PlaylistRowView(
                        summary: summary,
                        episodeCount: playlistEpisodeCount(for: summary),
                        hasUnplayedEpisodes: playlistHasUnplayedEpisodes(summary)
                    )
                        .modifier(PlaylistCollectionActionsModifier(summary: summary, onRename: requestRename))
                }
            } header: {
                Text("Playlists")
            }
        }
    }

    /// Nil while Show Note Button is off, which hides the row.
    @ViewBuilder
    private func notesSection(showsWithoutNotes: Bool) -> some View {
        if let notesCount, showsWithoutNotes || notesCount > 0 {
            Section {
                notesRow
            }
        }
    }

    /// A button rather than a NavigationLink, so it pushes Notes onto the
    /// Library's own path.
    private var notesRow: some View {
        Button(action: onOpenNotes) {
            HStack {
                Label("Notes", systemImage: "note.text")
                Spacer()
                if let notesCount, notesCount > 0 {
                    Text(notesCount, format: .number)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .librarySidebarSelection(.notes, style: .inline)
        .accessibilityValue((notesCount ?? 0) > 0 ? (notesCount ?? 0).formatted() : "")
        .accessibilityIdentifier("Library Notes Row")
    }

    /// With Show Note Button off this reads no notes revision, so note
    /// changes never reach the Library and nothing is counted.
    private var notesCountKey: LibraryNotesCountKey {
        let isEnabled = appModel.playbackSettings.showsPrivateNoteButtons
        return LibraryNotesCountKey(
            isEnabled: isEnabled,
            revision: isEnabled ? appModel.episodeNotes.allNotesRevision : 0
        )
    }

    private func loadNotesCount() {
        guard appModel.playbackSettings.showsPrivateNoteButtons else {
            notesCount = nil
            return
        }
        // A count that fails to load still shows the row, without a number.
        notesCount = (try? EpisodeNoteStore.noteCount(in: modelContext)) ?? 0
    }

    /// The grid has no list sections, so the playlists sit above the shows
    /// as tiles in the same columns, under the same titles.
    @ViewBuilder
    private func playlistsGridHeader(metrics: LibraryGridMetrics) -> some View {
        let playlists = appModel.playlists.playlists
        if !playlists.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                sectionTitle("Playlists")
                LazyVGrid(columns: metrics.columns, spacing: metrics.rowSpacing) {
                    ForEach(playlists) { summary in
                        LibraryPlaylistTileView(
                            summary: summary,
                            isCompact: metrics.isCompact,
                            episodeCount: playlistEpisodeCount(for: summary),
                            hasUnplayedEpisodes: playlistHasUnplayedEpisodes(summary)
                        )
                            .modifier(
                                PlaylistCollectionActionsModifier(
                                    summary: summary,
                                    onRename: requestRename,
                                    // Compact tiles are too narrow for swipe actions.
                                    supportsSwipeActions: !metrics.isCompact
                                )
                            )
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }

    private func chooseOPMLFile() {
        isChoosingOPMLFile = true
    }

    private func importOPMLFile(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let urls):
            if let url = urls.first {
                onImportOPMLFile(url)
            }
        case .failure(let error):
            opmlFileErrorMessage = error.localizedDescription
        }
    }

    /// The last launch's count until the rule's stores load, when every
    /// playlist would read as empty.
    private func playlistEpisodeCount(for summary: PlaylistSummary) -> Int? {
        appModel.playlistDisplayedEpisodeCount(for: summary)
    }

    private func playlistHasUnplayedEpisodes(_ summary: PlaylistSummary) -> Bool {
        appModel.playlistDisplayedHasUnplayedEpisodes(summary)
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.headline)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func promptNewPlaylist() {
        isShowingNewPlaylist = true
    }

    private func requestRename(_ summary: PlaylistSummary) {
        namePromptRequest = .rename(summary)
    }

    private func commitPlaylistName(_ request: PlaylistNamePromptRequest, name: String) {
        appModel.renamePlaylist(request.playlistID, to: name, modelContext: modelContext)
    }

    private func createPlaylist(name: String, tint: PlaylistTint) {
        let summary = appModel.performPlaylistMutation {
            appModel.playlists.create(
                name: name,
                rule: appModel.playlistDisplaySettings.newPlaylistRule,
                tint: tint,
                modelContext: modelContext
            )
        }
        pendingOpenPlaylistID = summary?.playlistID
    }

    /// Pushing from the sheet's own action would race its dismissal, so the
    /// new playlist opens once the sheet has closed. Both orders of the two
    /// state changes end here.
    private func openPendingPlaylistAfterSheet() {
        guard !isShowingNewPlaylist, let playlistID = pendingOpenPlaylistID else {
            return
        }
        pendingOpenPlaylistID = nil
        onOpenPlaylist(playlistID)
    }

    private func subscribeToSample() {
        guard !isSubscribingSample else {
            return
        }

        Task {
            await performSampleSubscription()
        }
    }

    private func performSampleSubscription() async {
        sampleSubscriptionErrorMessage = nil
        isSubscribingSample = true
        defer {
            isSubscribingSample = false
        }

        do {
            try await appModel.library.subscribe(
                to: OpenCastConstants.thisAmericanLifeFeedURL,
                modelContext: modelContext
            )
        } catch is CancellationError {
        } catch {
            sampleSubscriptionErrorMessage = error.localizedDescription
        }
    }
}
