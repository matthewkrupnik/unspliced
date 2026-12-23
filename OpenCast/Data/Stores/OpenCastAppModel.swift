import Foundation
import Observation
import OpenCastAnalysis
import OpenCastAnalysisProviders
import OpenCastCore
import OpenCastPlayback
import OpenCastTranscription
import SwiftData
import UserNotifications

@Observable
final class OpenCastAppModel {
    @ObservationIgnored lazy var systemActions = OpenCastSystemActionRouter(appModel: self)
    var systemSearchRequest: OpenCastSearchRequest?
    /// Only guards against a crash mid-listen: every deliberate exit flushes at once. A short
    /// interval keeps CloudKit's export machinery churning for the whole session.
    static let playbackProgressPersistenceInterval = Duration.seconds(60)

    let cacheController: OpenCastCacheController
    let httpClient: any OpenCastHTTPClient
    let helpContent: HelpContentStore
    let library: LibraryStore
    let downloads: DownloadStore
    let downloadSettings: DownloadSettingsStore
    let transcriptionModels: TranscriptionModelStore
    let transcriptionEngineSettings: TranscriptionEngineSettingsStore
    let appleSpeechAssets: AppleSpeechAssetStore
    let transcriptions: EpisodeTranscriptionStore
    let transcriptionRequests: EpisodeTranscriptionRequestCoordinator
    @ObservationIgnored private let adFreePassEnqueueContext: AdFreePassEnqueueContext
    let adAnalyses: EpisodeAdAnalysisStore
    let transcriptAnalyses: EpisodeTranscriptAnalysisStore
    let publisherChapters: PublisherChaptersStore
    let episodeNotes = EpisodeNotesChangeTracker()
    let transcriptIntelligence: TranscriptIntelligenceStore
    let analysisPolicy: AnalysisPolicySnapshotStore
    let analysisKeys: AnalysisProviderKeyStore
    let analysisProviderSelection: AnalysisProviderSelectionStore
    let analysisUsage: AnalysisUsageStore
    let analysisKeyTier: AnalysisKeyTierStore
    let analysisKeyNotice: AnalysisKeyNoticeStore
    let analysisKeyRequired: AnalysisKeyRequiredPresenter
    let analysisKeyTester: any AnalysisKeyTesting
    let analysisRuns: AnalysisRunRecordStore
    let analysisTrialStatus: AnalysisTrialStatusCache
    let analysisTrialReachability: AnalysisTrialReachability
    let analysisRoutes: AnalysisRouteResolver
    let analysisTransports: AnalysisTransportFactory
    let analysisTaskArbiter: AnalysisContinuedTaskArbiterImpl
    let analysisExecutionSession: AnalysisExecutionSession
    let adFreePass: EpisodeAdFreePassCoordinator
    let upNextQueue: UpNextQueueStore
    let playlists: PlaylistStore
    let playlistDisplaySettings: PlaylistDisplaySettingsStore
    let adFreePassBackgroundSession: EpisodeAdFreePassBackgroundSession
    let transcriptGenerationBackgroundSession: EpisodeTranscriptGenerationBackgroundSession
    let chargingCatchUp = AdFreePassChargingCatchUp()
    let transcriptImprovement: EpisodeTranscriptImprovementCoordinator
    let playback: AVFoundationPlaybackController
    let appearanceSettings: AppearanceSettingsStore
    let appIcon: AppIconStore
    let podcastEpisodeListSettings: PodcastEpisodeListSettingsStore
    let libraryDisplaySettings: LibraryDisplaySettingsStore
    let recentSearches: RecentSearchesStore
    let listeningHistory = ListeningHistoryStore()
    let playbackSettings: PlaybackSettingsStore
    let notificationSettings: NotificationSettingsStore
    let onboardingState: OnboardingStateStore
    let voiceBoostDiagnostics: VoiceBoostAudioTapDiagnostics?
    let exposesVoiceBoostDiagnosticsStatus: Bool
    let runsVoiceBoostDeviceProbe: Bool
    let podcastDirectoryService: any PodcastDirectoryService
    let podcastDirectoryResolver: DirectoryFeedCandidateResolver
    let knownPodcasts = KnownPodcastsStore()
    let syncStatus: SyncStatusStore
    let iCloudReupload: ICloudReuploadStore
    let allowsAutomaticFeedRefresh: Bool
    let adFreePassPresentationOverride: EpisodeAdFreePassPresentation?
    let adFreePassNotificationCenter: any AdFreePassNotificationCenter
    private(set) var finishedPlaybackPresentation: FinishedPlaybackPresentation?
    var isSceneActive = true {
        didSet {
            guard !isSceneActive, finishedPlaybackPresentation != nil else {
                return
            }

            dismissNowPlayingAndDiscardFinishedPlayback()
        }
    }
    var nowPlayingPresentationRequest = 0
    /// Single source of truth for Now Playing presentation; the root layer
    /// and tab views read this directly.
    var isNowPlayingPresented = false
    var hasNowPlayingPresentationContent: Bool {
        playback.currentEpisode != nil || finishedPlaybackPresentation != nil
    }
    var onboardingPresentationRequest = 0
    var dataNukeConfirmationPresentationRequest = 0
    var aiServicesSettingsPresentationRequest = 0
    var lastPlaybackError: String?
    var lastPlaylistError: String?
    private(set) var currentPlaylistSourceID: String?
    var currentPlaylistSource: PlaylistPlaybackSource? {
        guard let currentPlaylistSourceID,
              let summary = playlists.playlists.first(where: { $0.playlistID == currentPlaylistSourceID })
        else {
            return nil
        }
        return PlaylistPlaybackSource(playlistID: summary.playlistID, name: summary.name)
    }
    /// The library, downloads, playlist remainder, and playlist snapshots are all ready
    /// for list views to derive cross-store state without observing partial
    /// startup data.
    private(set) var coreStoresHydrated = false
    /// The library's episodes and progress have loaded, which is all most
    /// playlist counts read; set ahead of `coreStoresHydrated`.
    private(set) var libraryEpisodesLoaded = false
    /// The download records have loaded, which Downloaded Only counts read.
    private(set) var downloadRecordsLoaded = false
    /// Unsubscribe outcome surface, presented by the removal confirmation
    /// surfaces; unsubscribe failures never route through the playback error.
    var lastUnsubscribeErrorMessage: String?
    var importedSubscriptionsNotification: ImportedSubscriptionsNotification?
    var replacesNowPlayingArtworkWithPlaybackDiagnostics = false {
        didSet {
            guard oldValue != replacesNowPlayingArtworkWithPlaybackDiagnostics else {
                return
            }
            playback.setPlaybackDiagnosticsEnabled(replacesNowPlayingArtworkWithPlaybackDiagnostics)
        }
    }
    var isNukingData: Bool {
        dataNuke.isNukingData
    }
    var lastDataNukeErrorMessage: String? {
        dataNuke.lastErrorMessage
    }
    var dataNukeCompletionID: Int {
        dataNuke.completionID
    }
    var displayOnlySkipZones: [PlaybackSkipZone] {
        skipZones.displayOnlySkipZones
    }
    var currentEpisodeChapters: PlaybackChapterList {
        chapters.current
    }
    /// The playing chapter's art; nil shows the episode artwork.
    var currentChapterArtworkURL: URL? {
        chapters.currentArtworkURL
    }
    #if DEBUG
    var lastVoiceBoostDeviceProbeResult: String?
    var lastVoiceBoostDeviceProbeReportStatus: String?
    var lastVoiceBoostDeviceProbeApplicationState: String?
    #endif
    @ObservationIgnored private var coreStoresLoadTask: Task<Void, Never>?
    @ObservationIgnored private var playbackDependenciesLoadTask: Task<Void, Never>?
    /// Automatic ad detection retries this launch, by episode ID.
    @ObservationIgnored private var automaticAdDetectionRetries: [String: Int] = [:]
    @ObservationIgnored private var playbackSurfaceHydrationTask: Task<Void, Never>?
    /// Flips in the same turn that loads the restorable episode, so the
    /// queue accessory can key off it without ever preceding a restore.
    private(set) var hasRestoredPlaybackSurface = false
    @ObservationIgnored private(set) var playbackSurfaceRestorationCount = 0
    @ObservationIgnored var playbackProgressFlushObserver: (() -> Void)?
    @ObservationIgnored private var progressPersistenceTask: Task<Void, Never>?
    @ObservationIgnored private var progressBoundaryPersistenceTask: Task<Void, Never>?
    @ObservationIgnored private var listeningHistoryTask: Task<Void, Never>?
    @ObservationIgnored private var playbackPerformanceStateTask: Task<Void, Never>?
    @ObservationIgnored private let playbackRestorePreference = PlaybackRestorePreferenceStore()
    @ObservationIgnored private(set) var deferredPlaybackTeardownTask: Task<Void, Never>?
    /// Where the loaded episode stood when its progress was last saved, or
    /// where launch restore put it: until playback moves from there, a flush
    /// has nothing to add, and saving would persist the restore's smart-resume
    /// rewind or overwrite newer progress synced from another device.
    @ObservationIgnored private var persistedPlayback: (episodeID: String, position: TimeInterval)?
    @ObservationIgnored private let skipZones: PlaybackSkipZoneCoordinator
    @ObservationIgnored private let chapters: PlaybackChaptersCoordinator
    @ObservationIgnored let downloadCleanup: DownloadCleanupCoordinator
    @ObservationIgnored let autoDownloads: PodcastAutoDownloadCoordinator
    @ObservationIgnored private let appAttestSuspension: AppAttestSuspension
    @ObservationIgnored private let dataNuke: DataNukeRunner
    @ObservationIgnored private let siriMediaDiscovery: SiriMediaDiscovery
    @ObservationIgnored let resumeWidgetPublisher: ResumeWidgetPublisher?
    @ObservationIgnored private var siriMediaUserContextObservationTask: Task<Void, Never>?
    @ObservationIgnored private var hasRunVoiceBoostDeviceProbe = false
    @ObservationIgnored private var importedSubscriptionsNotificationID = 0
    @ObservationIgnored private let unsubscribeSidecarCleanupOverride: ((String, [String], ModelContext) throws -> Void)?
    @ObservationIgnored private let transcriptAnalysisQueue: TranscriptAnalysisQueue
    @ObservationIgnored private var pendingLegacyLocalPlaylists: LegacyLocalPlaylistSnapshot?
    @ObservationIgnored private let playlistMigrationDefaults: UserDefaults
    @ObservationIgnored private let playlistCountSnapshots: PlaylistCountSnapshotStore

    init(
        appAttestSuspension: AppAttestSuspension = .shared,
        cacheController: OpenCastCacheController = OpenCastCacheController(),
        httpClient: (any OpenCastHTTPClient)? = nil,
        helpContent: HelpContentStore? = nil,
        library: LibraryStore? = nil,
        localLibraryCacheStore: (any LocalLibraryCacheStore)? = nil,
        downloads: DownloadStore = DownloadStore(),
        downloadSettings: DownloadSettingsStore = DownloadSettingsStore(),
        currentNetworkPath: @escaping () async -> NetworkPathSnapshot = NetworkPathObserver.currentPath,
        transcriptionModels: TranscriptionModelStore = TranscriptionModelStore(),
        transcriptionEngineSettings: TranscriptionEngineSettingsStore = TranscriptionEngineSettingsStore(),
        appleSpeechAssets: AppleSpeechAssetStore = AppleSpeechAssetStore(),
        transcriptions: EpisodeTranscriptionStore = EpisodeTranscriptionStore(),
        adAnalyses: EpisodeAdAnalysisStore = EpisodeAdAnalysisStore(),
        transcriptAnalyses: EpisodeTranscriptAnalysisStore = EpisodeTranscriptAnalysisStore(),
        transcriptIntelligence: TranscriptIntelligenceStore = TranscriptIntelligenceStore(),
        analysisPolicy: AnalysisPolicySnapshotStore = AnalysisPolicySnapshotStore.live(),
        analysisKeys: AnalysisProviderKeyStore = AnalysisProviderKeyStore(storage: KeychainAnalysisProviderKeyStorage()),
        analysisProviderSelection: AnalysisProviderSelectionStore = AnalysisProviderSelectionStore(),
        analysisUsage: AnalysisUsageStore = AnalysisUsageStore(),
        analysisKeyTier: AnalysisKeyTierStore = AnalysisKeyTierStore(),
        analysisKeyNotice: AnalysisKeyNoticeStore = AnalysisKeyNoticeStore(),
        analysisKeyRequired: AnalysisKeyRequiredPresenter = AnalysisKeyRequiredPresenter(),
        analysisKeyTester: any AnalysisKeyTesting = AnalysisProviderKeyTester(),
        adFreePass: EpisodeAdFreePassCoordinator = EpisodeAdFreePassCoordinator(),
        upNextQueue: UpNextQueueStore = UpNextQueueStore(),
        playlistDisplaySettings: PlaylistDisplaySettingsStore = PlaylistDisplaySettingsStore(),
        adFreePassBackgroundSession: EpisodeAdFreePassBackgroundSession = EpisodeAdFreePassBackgroundSession(),
        transcriptGenerationBackgroundSession: EpisodeTranscriptGenerationBackgroundSession = EpisodeTranscriptGenerationBackgroundSession(),
        analysisRuns: AnalysisRunRecordStore = AnalysisRunRecordStore(),
        analysisTrialConnection: AnalysisTrialConnection = AnalysisTrialConnection(),
        analysisTrialReachability: AnalysisTrialReachability? = nil,
        analysisTransportFixture: AnalysisUITestTransportMode? = nil,
        analysisContinuedTaskScheduler: (any AnalysisContinuedTaskScheduling)? = nil,
        analysisTrialStatusDefaults: UserDefaults = .standard,
        playback: AVFoundationPlaybackController? = nil,
        appearanceSettings: AppearanceSettingsStore = AppearanceSettingsStore(),
        appIcon: AppIconStore = AppIconStore(),
        podcastEpisodeListSettings: PodcastEpisodeListSettingsStore = PodcastEpisodeListSettingsStore(),
        libraryDisplaySettings: LibraryDisplaySettingsStore = LibraryDisplaySettingsStore(),
        recentSearches: RecentSearchesStore = RecentSearchesStore(),
        playbackSettings: PlaybackSettingsStore = PlaybackSettingsStore(),
        notificationSettings: NotificationSettingsStore = NotificationSettingsStore(),
        onboardingState: OnboardingStateStore = OnboardingStateStore(),
        voiceBoostDiagnostics: VoiceBoostAudioTapDiagnostics? = nil,
        exposesVoiceBoostDiagnosticsStatus: Bool = false,
        runsVoiceBoostDeviceProbe: Bool = false,
        podcastDirectoryService: (any PodcastDirectoryService)? = nil,
        podcastDirectoryResolver: DirectoryFeedCandidateResolver? = nil,
        syncStatus: SyncStatusStore = SyncStatusStore(),
        iCloudReupload: ICloudReuploadStore = ICloudReuploadStore(),
        allowsAutomaticFeedRefresh: Bool = true,
        adFreePassPresentationOverride: EpisodeAdFreePassPresentation? = nil,
        adFreePassQueueOverride: AdFreePassQueueUITestOverride? = nil,
        uiTestSeededChapters: PlaybackChapterList? = nil,
        adFreePassNotificationCenter: (any AdFreePassNotificationCenter)? = nil,
        siriMediaDiscovery: SiriMediaDiscovery = SiriMediaDiscovery(),
        resumeWidgetPublisher: ResumeWidgetPublisher? = nil,
        unsubscribeSidecarCleanupOverride: ((String, [String], ModelContext) throws -> Void)? = nil,
        legacyLocalPlaylists: LegacyLocalPlaylistSnapshot? = nil,
        playlistMigrationDefaults: UserDefaults = .standard,
        playlistCountDefaults: UserDefaults = .standard
    ) {
        // Before any session configuration is built: configurations capture
        // the user agent at creation time.
        if let marketingVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            OpenCastURLSessionFactory.setMarketingVersion(marketingVersion)
        }
        let resolvedHTTPClient = httpClient ?? URLSessionOpenCastHTTPClient(
            configuration: OpenCastURLSessionFactory.sharedConfiguration(
                cacheDirectory: cacheController.httpCacheDirectory
            )
        )

        self.appAttestSuspension = appAttestSuspension
        self.cacheController = cacheController
        self.httpClient = resolvedHTTPClient
        self.helpContent = helpContent ?? HelpContentStore()
        // Remote help copies were cached here before help became bundled-only.
        try? FileManager.default.removeItem(
            at: cacheController.rootDirectory.appending(path: "HelpContent", directoryHint: .isDirectory)
        )
        let resolvedLibrary = library ?? LibraryStore(
            feedService: DefaultFeedService(httpClient: resolvedHTTPClient),
            localCache: localLibraryCacheStore ?? SQLiteLocalLibraryCacheStore(
                databaseURL: SQLiteLocalLibraryCacheStore.defaultDatabaseURL()
            )
        )
        self.library = resolvedLibrary
        let publisherChapters = PublisherChaptersStore(
            httpClient: resolvedHTTPClient,
            localCache: resolvedLibrary.localCache
        )
        self.publisherChapters = publisherChapters
        self.downloads = downloads
        self.downloadSettings = downloadSettings
        self.transcriptionModels = transcriptionModels
        self.transcriptionEngineSettings = transcriptionEngineSettings
        self.appleSpeechAssets = appleSpeechAssets
        self.transcriptions = transcriptions
        transcriptions.episodeSearchIndexStore = resolvedLibrary.localCache
        self.transcriptionRequests = EpisodeTranscriptionRequestCoordinator(
            library: resolvedLibrary,
            downloads: downloads,
            transcriptionModels: transcriptionModels,
            transcriptionEngineSettings: transcriptionEngineSettings,
            appleSpeechAssets: appleSpeechAssets,
            transcriptions: transcriptions
        )
        self.adAnalyses = adAnalyses
        self.transcriptAnalyses = transcriptAnalyses
        self.transcriptIntelligence = transcriptIntelligence
        self.analysisPolicy = analysisPolicy
        self.analysisKeys = analysisKeys
        self.analysisProviderSelection = analysisProviderSelection
        self.analysisUsage = analysisUsage
        self.analysisKeyTier = analysisKeyTier
        self.analysisKeyNotice = analysisKeyNotice
        self.analysisKeyRequired = analysisKeyRequired
        self.analysisKeyTester = analysisKeyTester
        self.analysisRuns = analysisRuns
        let trialStatus = AnalysisTrialStatusCache(defaults: analysisTrialStatusDefaults) { [snapshotStore = analysisPolicy, analysisTrialConnection] in
            await analysisTrialConnection.fetchStatus(trialEndpoint: snapshotStore.snapshot.bundle.trial.endpoint)
        }
        analysisTrialStatus = trialStatus
        let trialReachability = analysisTrialReachability ?? AnalysisTrialReachability { [snapshotStore = analysisPolicy, analysisTrialConnection] in
            await analysisTrialConnection.isReachable(trialEndpoint: snapshotStore.snapshot.bundle.trial.endpoint)
        }
        self.analysisTrialReachability = trialReachability
        analysisTransports = AnalysisTransportFactory(
            policy: analysisPolicy,
            runs: analysisRuns,
            keys: analysisKeys.storage,
            fixture: analysisTransportFixture
        )
        analysisTaskArbiter = AnalysisContinuedTaskArbiterImpl()
        analysisExecutionSession = AnalysisExecutionSession(
            identifier: AnalysisContinuedTaskArbiterImpl.chaptersSummaryIdentifier,
            title: "Chapters & Summary",
            scheduler: analysisContinuedTaskScheduler ?? BGContinuedProcessingAnalysisScheduler(),
            arbiter: analysisTaskArbiter
        )
        analysisTaskArbiter.chaptersSummarySession = analysisExecutionSession
        analysisRoutes = AnalysisRouteResolver(
            keys: analysisKeys,
            policy: analysisPolicy,
            storedChoice: { [analysisProviderSelection] feature in
                analysisProviderSelection.storedChoice(for: feature)
            },
            trialStatus: trialStatus,
            trial: analysisTrialConnection,
            trialReachability: trialReachability,
            runs: analysisRuns
        )
        transcriptAnalysisQueue = TranscriptAnalysisQueue(
            transcriptAnalyses: transcriptAnalyses,
            transcriptions: transcriptions,
            library: resolvedLibrary,
            publisherChapters: publisherChapters
        )
        // Unowned: the library holds this store among its sidecar migrators,
        // so a strong capture is a cycle; the app model keeps both alive.
        let playlists = PlaylistStore(saveSyncedStore: { [unowned resolvedLibrary] modelContext in
            try resolvedLibrary.saveSyncedStore(modelContext)
        })
        // The notes tracker goes first: the applier re-keys notes before any
        // migrator runs, so it must stage them before a later migrator can throw.
        resolvedLibrary.episodeSidecarMigrators = [episodeNotes, downloads, transcriptions, adAnalyses, transcriptAnalyses, playlists]
        notificationSettings.feedHealthRecorder = { [weak resolvedLibrary] records in
            await resolvedLibrary?.recordNotificationFeedHealth(records)
        }
        adFreePassEnqueueContext = AdFreePassEnqueueContext(
            downloads: downloads,
            transcriptionModels: transcriptionModels,
            appleSpeechAssets: appleSpeechAssets,
            transcriptions: transcriptions,
            adAnalyses: adAnalyses
        )
        self.adFreePass = adFreePass
        self.upNextQueue = upNextQueue
        self.playlists = playlists
        pendingLegacyLocalPlaylists = legacyLocalPlaylists
        self.playlistMigrationDefaults = playlistMigrationDefaults
        playlistCountSnapshots = PlaylistCountSnapshotStore(defaults: playlistCountDefaults)
        self.playlistDisplaySettings = playlistDisplaySettings
        self.adFreePassBackgroundSession = adFreePassBackgroundSession
        self.transcriptGenerationBackgroundSession = transcriptGenerationBackgroundSession
        self.transcriptImprovement = EpisodeTranscriptImprovementCoordinator(
            appleSpeechAssets: appleSpeechAssets,
            transcriptions: transcriptions
        )
        self.playback = playback ?? AVFoundationPlaybackController(
            nowPlayingArtworkLoader: SharedNowPlayingArtworkLoader()
        )
        self.playback.setEventLogHandler { message in
            Task { await PlaybackEventLog.shared.record(message) }
        }

        skipZones = PlaybackSkipZoneCoordinator(
            playback: self.playback,
            downloads: downloads,
            transcriptions: transcriptions,
            adAnalyses: adAnalyses
        )
        chapters = PlaybackChaptersCoordinator(
            playback: self.playback,
            library: resolvedLibrary,
            transcriptions: transcriptions,
            transcriptAnalyses: transcriptAnalyses,
            publisherChapters: publisherChapters
        )
        downloadCleanup = DownloadCleanupCoordinator(
            downloads: downloads,
            transcriptions: transcriptions,
            library: resolvedLibrary,
            playback: self.playback,
            adFreePass: adFreePass,
            settings: downloadSettings,
            // The fork has no remote transcription jobs to protect.
            remoteJobEpisodeIDs: { [] }
        )
        autoDownloads = PodcastAutoDownloadCoordinator(
            library: resolvedLibrary,
            downloads: downloads,
            settings: downloadSettings,
            currentNetworkPath: currentNetworkPath
        )
        self.appearanceSettings = appearanceSettings
        self.appIcon = appIcon
        self.podcastEpisodeListSettings = podcastEpisodeListSettings
        self.libraryDisplaySettings = libraryDisplaySettings
        self.recentSearches = recentSearches
        self.playbackSettings = playbackSettings
        self.notificationSettings = notificationSettings
        self.onboardingState = onboardingState
        self.voiceBoostDiagnostics = voiceBoostDiagnostics
        self.exposesVoiceBoostDiagnosticsStatus = exposesVoiceBoostDiagnosticsStatus
        self.runsVoiceBoostDeviceProbe = runsVoiceBoostDeviceProbe
        let resolvedPodcastDirectoryService = podcastDirectoryService
            ?? Self.defaultPodcastDirectoryService(httpClient: resolvedHTTPClient)
        self.podcastDirectoryService = resolvedPodcastDirectoryService
        self.podcastDirectoryResolver = podcastDirectoryResolver ?? DirectoryFeedCandidateResolver(
            feedService: DefaultFeedService(httpClient: resolvedHTTPClient)
        )
        self.syncStatus = syncStatus
        self.iCloudReupload = iCloudReupload
        self.allowsAutomaticFeedRefresh = allowsAutomaticFeedRefresh
        self.adFreePassPresentationOverride = adFreePassPresentationOverride
        self.adFreePassNotificationCenter = adFreePassNotificationCenter ?? UNUserNotificationCenter.current()
        self.siriMediaDiscovery = siriMediaDiscovery
        self.resumeWidgetPublisher = resumeWidgetPublisher
        dataNuke = DataNukeRunner(
            syncStatus: syncStatus,
            library: resolvedLibrary,
            downloads: downloads,
            transcriptions: transcriptions,
            adAnalyses: adAnalyses,
            transcriptAnalyses: transcriptAnalyses,
            transcriptionModels: transcriptionModels,
            cacheController: cacheController,
            siriMediaDiscovery: siriMediaDiscovery,
            customSkipSoundFiles: playbackSettings.customSkipSoundFiles,
            appAttestSuspension: appAttestSuspension
        )
        self.unsubscribeSidecarCleanupOverride = unsubscribeSidecarCleanupOverride
        self.transcriptions.onEpisodeStateChanged = { [weak self] episodeID in
            self?.skipZones.refreshIfCurrentEpisode(episodeID: episodeID)
            self?.chapters.refreshIfCurrentEpisode(episodeID: episodeID)
        }
        self.downloads.onEpisodeStateChanged = { [weak self] episodeID in
            self?.skipZones.refreshIfCurrentEpisode(episodeID: episodeID)
            self?.chapters.refreshIfCurrentEpisode(episodeID: episodeID)
        }
        self.downloads.onDownloadCompleted = { [weak self] record, modelContext in
            self?.downloadCleanup.deferTrim(forPodcastID: record.podcastID, modelContext: modelContext)
            self?.autoDetectAdsOnDownloadIfQualified(record, modelContext: modelContext)
            self?.prepareSmartSpeedPausesIfEnabled(record)
            self?.prefetchChaptersForOffline(episodeID: record.episodeID)
        }
        self.transcriptAnalyses.producer = makeChaptersSummaryProducer()
        self.transcriptAnalyses.dispatchedRunLookup = { [analysisRuns] episodeID in
            analysisRuns.latestDispatched(feature: .chaptersSummary, episodeID: episodeID).map { record in
                ChaptersSummaryDispatchedRun(
                    runID: record.id,
                    transcriptFingerprint: record.transcriptFingerprint,
                    startedAt: record.startedAt
                )
            }
        }
        self.transcriptAnalyses.openRunEpisodeIDs = { [analysisRuns] in
            analysisRuns.records(limit: AnalysisRunRecordStore.maximumRecords)
                .filter { $0.feature == .chaptersSummary && ($0.state == .dispatched || $0.state == .expired) }
                .map(\.episodeID)
        }
        self.transcriptAnalyses.onRunInterrupted = { [weak self] modelContext in
            guard let self, self.isSceneActive else {
                return
            }
            self.transcriptAnalysisQueue.resumeInterruptedRuns(modelContext: modelContext)
        }
        self.transcriptAnalyses.onEpisodeStateChanged = { [weak self] episodeID in
            self?.chapters.refreshIfCurrentEpisode(episodeID: episodeID)
        }
        transcriptAnalysisQueue.resolveEpisode = { [weak self] episodeID in
            self?.episodeSnapshot(for: episodeID)
        }
        adAnalyses.resolveEpisode = { [weak self] episodeID in self?.episodeSnapshot(for: episodeID) }
        adFreePass.uiTestQueueOverride = adFreePassQueueOverride
        chapters.uiTestOverride = uiTestSeededChapters
        adFreePass.uiTestEpisodeSnapshotResolver = { [weak self] episodeID in
            self?.episodeSnapshot(for: episodeID)
        }
        dataNuke.prepareRuntime = { [weak self] in
            await self?.prepareRuntimeForDataNuke()
        }
        // Delete Data holds App Attest admission closed while it runs, and
        // the AdAnalysisWorker (the only analysis server) forgets this install.
        dataNuke.deregisterServices = { [appAttestSuspension, adAnalyses] in
            appAttestSuspension.suspend()
            await adAnalyses.deregisterService()
        }
        dataNuke.resetRuntime = { [weak self] modelContext in
            await self?.resetRuntimeStateAfterDataNuke(modelContext: modelContext)
        }
        self.transcriptions.onAppleSpeechRunInterrupted = { [weak self] episodeID, restoredPriorTranscript in
            self?.scheduleTranscriptionInterruptedNotificationIfNeeded(
                episodeID: episodeID,
                restoredPriorTranscript: restoredPriorTranscript
            )
        }
        self.adAnalyses.onEpisodeStateChanged = { [weak self] episodeID in
            self?.skipZones.refreshIfCurrentEpisode(episodeID: episodeID)
        }
        // Built here, after the analysis members it reads.
        if adAnalyses.runEnvironment == nil {
            adAnalyses.runEnvironment = EpisodeAdAnalysisLiveRunEnvironment(
                routes: analysisRoutes,
                transports: analysisTransports,
                runs: analysisRuns,
                usage: analysisUsage,
                keyTier: analysisKeyTier,
                trialStatus: analysisTrialStatus,
                policy: analysisPolicy,
                presentKeyRequired: { [weak self] reason in
                    self?.presentAnalysisKeyRequired(feature: .adDetection, reason: reason)
                },
                holdsContinuedProcessingCard: { [weak self] in
                    self?.adFreePassBackgroundSession.isProtectingBackgroundExecution ?? false
                }
            )
        }
        self.adFreePass.onStageChange = { [weak self] stage, queueContext in
            self?.adFreePassBackgroundSession.noteStage(stage, queueContext: queueContext)
        }
        self.adFreePass.onQueueTerminal = { [weak self] outcome in
            guard let self else {
                return
            }
            // Read before the session notes the terminal, which ends its card.
            let wasCardArmed = self.adFreePassBackgroundSession.isArmed
            self.adFreePassBackgroundSession.noteQueueTerminal(outcome)
            self.chargingCatchUp.noteQueueTerminal(outcome)
            self.scheduleAdFreePassCompletionNotificationIfNeeded(terminal: outcome, wasCardArmed: wasCardArmed)
        }
        self.adFreePass.isBackgroundProtected = { [weak self] in
            guard let self else {
                return false
            }
            return self.adFreePassBackgroundSession.isProtectingBackgroundExecution
                || self.chargingCatchUp.isRunning
        }
        chargingCatchUp.hasPendingWork = { [weak self] in
            guard let self else {
                return false
            }
            return self.adFreePass.activeItem != nil || !self.adFreePass.queueItems.isEmpty
        }
        chargingCatchUp.isQueueRunning = { [weak self] in
            self?.adFreePass.queueState == .running
        }
        self.adFreePass.allowsUnattendedWork = { [weak self] in
            self?.unattendedQueueWorkPolicy.allowsUnattendedWork ?? false
        }
        self.adFreePass.onKeyRequired = { [weak self] reason in
            self?.presentAnalysisKeyRequired(feature: .adDetection, reason: reason)
        }
        analysisTrialStatus.onStatus = { [weak self] status in
            self?.analysisKeyNotice.trialStatus = status
        }
        analysisTaskArbiter.otherCardArmed = { [weak self] in
            guard let self else { return false }
            return self.adFreePassBackgroundSession.isArmed
                || self.transcriptGenerationBackgroundSession.isArmed
        }
        self.adFreePass.prefersAppleSpeech = { [weak self] in
            self?.transcriptionEngineSettings.prefersAppleSpeech ?? false
        }
        self.transcriptionRequests.onPhaseChange = { [weak self] phase in
            guard let self else {
                return
            }
            self.transcriptGenerationBackgroundSession.notePhase(phase)
            if phase == .transcribingAppleSpeech {
                self.requestLocalNotificationAuthorizationIfNeeded()
            }
        }
        transcriptGenerationBackgroundSession.installFraction = { [weak self] in
            guard case .installing(let progress) = self?.transcriptionModels.state,
                  progress.totalByteCount > 0
            else {
                return nil
            }
            return Double(progress.completedByteCount) / Double(progress.totalByteCount)
        }
        transcriptGenerationBackgroundSession.transcriptionProgress = { [weak self] in
            guard let self,
                  let episodeID = self.transcriptionRequests.request?.episodeID
            else {
                return nil
            }
            return self.transcriptions.progressByEpisodeID[episodeID]
        }
        startSiriMediaUserContextObservation()
    }

    deinit {
        siriMediaUserContextObservationTask?.cancel()
        unattendedQueueWorkObservationTask?.cancel()
    }

    func ensureCoreStoresLoaded(modelContext: ModelContext) async {
        playback.setRemotePlaybackRateChangeHandler { [weak self, weak modelContext] rate in
            guard let self, let modelContext else {
                return
            }
            self.setPlaybackRate(rate, modelContext: modelContext)
        }
        playback.setEpisodeFinishedHandler { [weak self, weak modelContext] episode, policy in
            guard let self, let modelContext else {
                return
            }
            handlePlaybackEpisodeFinished(
                episode,
                policy: policy,
                modelContext: modelContext
            )
        }
        playback.setSeekRecordedHandler { [weak self, weak modelContext] episode, from, to in
            guard let self, let modelContext else {
                return
            }
            let episodeID = episode.id.rawValue
            listeningHistory.recordSeek(
                episodeID: episodeID,
                podcastID: episode.podcastID.rawValue,
                from: from,
                to: to,
                duration: sanitizedDuration(playback.duration ?? episode.duration),
                hadDownload: downloads.record(for: episodeID)?.state == .completed,
                modelContext: modelContext
            )
        }
        if let coreStoresLoadTask {
            await coreStoresLoadTask.value
            return
        }

        coreStoresHydrated = false
        libraryEpisodesLoaded = false
        downloadRecordsLoaded = false
        let task = Task {
            // Before the library publishes, so a stored layout doesn't
            // flash the default container first, and a stored Inbox filter
            // applies to the first render.
            libraryDisplaySettings.load(modelContext: modelContext)
            playlistDisplaySettings.load(modelContext: modelContext)
            // A handful of SwiftData rows, so the Library draws its
            // rows at once instead of waiting out the library's cache load.
            migrateLegacyLocalPlaylists(modelContext: modelContext)
            playlists.sortOrder = playlistDisplaySettings.sortOrder
            playlists.load(modelContext: modelContext)
            if let message = playlists.consumeLastErrorMessage() {
                lastPlaylistError = message
            }
            analysisProviderSelection.load(modelContext: modelContext)
            analysisUsage.load(modelContext: modelContext)
            analysisKeyTier.load(modelContext: modelContext)
            analysisKeyNotice.load(modelContext: modelContext)
            analysisTrialReachability.start()
            let didLoadLibrary = await library.load(modelContext: modelContext)
            libraryEpisodesLoaded = true
            await downloads.load(modelContext: modelContext)
            downloadRecordsLoaded = true
            listeningHistory.load(modelContext: modelContext)
            downloadSettings.load(modelContext: modelContext)
            migrateLegacyAutoDownloadPreferences(modelContext: modelContext)
            playbackSettings.load(modelContext: modelContext, playback: playback)
            podcastEpisodeListSettings.load(modelContext: modelContext)
            upNextQueue.load(
                resolveEpisode: { [weak self] episodeID in
                    self?.episodeSnapshot(for: episodeID)
                },
                mayPruneUnresolved: didLoadLibrary,
                modelContext: modelContext
            )
            if let message = upNextQueue.consumeLastErrorMessage() {
                lastPlaylistError = message
            }
            coreStoresHydrated = true
            // After hydration: the Keychain read runs off the main actor and
            // no list view waits on it.
            await analysisKeys.refreshPresences()
        }
        coreStoresLoadTask = task
        await task.value
    }

    @discardableResult
    func reloadPlaylistsAfterSyncedChange(modelContext: ModelContext) -> PlaylistReloadChange {
        let change = playlists.reload(modelContext: modelContext)
        // Not the playlist alert: this runs on every synced refresh, and a
        // store that keeps failing would re-present it each time.
        if let message = playlists.consumeLastErrorMessage() {
            syncStatus.recordLibraryActivityFailure(message)
        }
        // A renamed playlist's donations still carry the old name, which Siri
        // would keep offering.
        siriMediaDiscovery.deleteDonations(
            forPlaylistIDs: change.removedPlaylistIDs.union(change.renamedPlaylistIDs)
        )
        return change
    }

    /// Settings → iCloud Sync → Replace iCloud Data: makes iCloud match this
    /// device. Every synced row is recreated in one save, then
    /// `ICloudReuploadStore` removes the iCloud records older than the
    /// re-upload once the new copies are all there.
    func reuploadICloudData(modelContext: ModelContext) throws {
        let startedAt = Date.now
        do {
            if try SyncedRecordRecreator.recreateAll(modelContext: modelContext) > 0 {
                try library.saveSyncedStore(modelContext)
            }
        } catch {
            modelContext.rollback()
            throw error
        }
        try library.republishRecreatedSyncedRecords(modelContext: modelContext)
        iCloudReupload.begin(cutoff: startedAt.addingTimeInterval(-ICloudReuploadPlan.cutoffMargin)) {
            try SyncedRecordRecreator.localCounts(modelContext: modelContext)
        }
    }

    func resumeICloudReuploadIfPending(modelContext: ModelContext) {
        iCloudReupload.resumeIfPending {
            try SyncedRecordRecreator.localCounts(modelContext: modelContext)
        }
    }

    /// Runs duplicate repair and reloads playlists when the pass changed their
    /// rows. A pass that failed reloads too: its save can have landed before
    /// the failure, and memory must not write pre-merge content back.
    @discardableResult
    func repairSyncDuplicates(modelContext: ModelContext) async -> SyncRepairResult? {
        let result = await syncStatus.repairDuplicates(modelContext: modelContext, libraryStore: library)
        if result?.playlistRowsChanged ?? true {
            reloadPlaylistsAfterSyncedChange(modelContext: modelContext)
        }
        return result
    }

    func repairSyncDuplicatesReportingActivity(modelContext: ModelContext) async -> Bool {
        syncStatus.beginLibraryActivity(.repairingDuplicates)
        await repairSyncDuplicates(modelContext: modelContext)

        if let errorMessage = syncStatus.lastRepairErrorMessage {
            syncStatus.recordLibraryActivityFailure(errorMessage)
            return false
        }

        return true
    }

    func reloadPersistedDataAndRepairDuplicates(modelContext: ModelContext) async -> Bool {
        syncStatus.beginLibraryActivity(.reloading)

        do {
            try await library.reloadPersistedData(modelContext: modelContext)
        } catch {
            syncStatus.recordLibraryActivityFailure(error.localizedDescription)
            return false
        }
        reloadPlaylistsAfterSyncedChange(modelContext: modelContext)

        guard await repairSyncDuplicatesReportingActivity(modelContext: modelContext) else {
            return false
        }
        refreshCurrentPlaybackSettings(modelContext: modelContext)
        return true
    }

    /// Runs at most once per launch, before the first playlist load. A failure
    /// leaves the completion flag unset, so the next launch retries.
    private func migrateLegacyLocalPlaylists(modelContext: ModelContext) {
        guard let snapshot = pendingLegacyLocalPlaylists else {
            return
        }
        pendingLegacyLocalPlaylists = nil
        do {
            try PlaylistLocalStoreMigration.apply(
                snapshot,
                modelContext: modelContext,
                defaults: playlistMigrationDefaults,
                save: library.saveSyncedStore
            )
        } catch {
            lastPlaylistError = "Unable to move playlists into iCloud sync: \(error.localizedDescription)"
        }
    }

    /// Transcripts and ad analyses back the skip zones installed on load. A CarPlay-only launch has
    /// no phone setup pass, so both surfaces share this one-shot.
    func ensurePlaybackDependenciesLoaded(modelContext: ModelContext) async {
        if let playbackDependenciesLoadTask {
            await playbackDependenciesLoadTask.value
            return
        }

        let task = Task {
            loadLocalTranscriptionState(modelContext: modelContext)
        }
        playbackDependenciesLoadTask = task
        await task.value
    }

    func ensurePlaybackSurfaceLoaded(modelContext: ModelContext) async {
        await ensureCoreStoresLoaded(modelContext: modelContext)
        await ensurePlaybackDependenciesLoaded(modelContext: modelContext)
    }

    func ensurePlaybackSurfaceHydrated(modelContext: ModelContext) async {
        if let playbackSurfaceHydrationTask {
            await playbackSurfaceHydrationTask.value
            return
        }

        let task = Task {
            await ensurePlaybackSurfaceLoaded(modelContext: modelContext)
            restorePlaybackSurfaceIfNeeded(modelContext: modelContext)
        }
        playbackSurfaceHydrationTask = task
        await task.value
    }

    /// The stale-feed refresh stays out of playback hydration: Siri, App Intents and system actions
    /// share that short-lived path.
    func ensureCarPlaySurfaceHydratedAndRefreshed(modelContext: ModelContext) async {
        await ensurePlaybackSurfaceHydrated(modelContext: modelContext)
        guard !Task.isCancelled else {
            return
        }

        await refreshLibraryIfStale(modelContext: modelContext)
    }

    func restorePlaybackSurfaceIfNeeded(modelContext: ModelContext) {
        guard !hasRestoredPlaybackSurface else {
            return
        }

        hasRestoredPlaybackSurface = true
        playbackSurfaceRestorationCount += 1
        startPlaybackProgressPersistence(modelContext: modelContext)
        startPlaybackPerformanceStateReporting()
        startResumeWidgetPublication()
        restorePreviousPlaybackIfAvailable(modelContext: modelContext)
        restoreAdFreePassQueue(modelContext: modelContext)
        downloadCleanup.beginAutomaticCleanup(modelContext: modelContext)
    }

    /// The playback state the system attributes metrics to. Reported here
    /// rather than from a view: views stop updating while the app plays in the
    /// background, and a CarPlay-only launch builds none, which left the
    /// reported state hours stale.
    private func startPlaybackPerformanceStateReporting() {
        guard playbackPerformanceStateTask == nil else {
            return
        }

        playbackPerformanceStateTask = Task { [weak self] in
            for await state in Observations({ self?.playback.state ?? .idle }) {
                guard !Task.isCancelled else {
                    return
                }

                PerformanceStateReporter.shared.transition(.playback, to: PerformanceStateReporter.playbackLabel(for: state))
            }
        }
    }

    /// Progress persistence has to outlive any one scene: a CarPlay-only launch
    /// never builds the phone scene, and without this a whole drive's listening
    /// would be lost when the process goes away.
    func startPlaybackProgressPersistence(modelContext: ModelContext) {
        guard progressPersistenceTask == nil else {
            return
        }

        progressPersistenceTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.playbackProgressPersistenceInterval)
                guard let self, !Task.isCancelled else {
                    return
                }
                guard playback.state == .playing else {
                    continue
                }

                flushPlaybackProgress(
                    modelContext: modelContext,
                    refreshObservableProgress: isSceneActive
                )
            }
        }

        progressBoundaryPersistenceTask = Task { [weak self] in
            for await _ in Observations({ self?.playback.progressBoundaryID ?? 0 }) {
                guard let self, !Task.isCancelled else {
                    return
                }

                flushPlaybackProgress(
                    modelContext: modelContext,
                    refreshObservableProgress: isSceneActive && !isNowPlayingPresented
                )
            }
        }

        listeningHistoryTask = Task { [weak self] in
            var previous: ListeningHistoryPlaybackActivity?
            for await activity in Observations({
                ListeningHistoryPlaybackActivity(
                    episodeID: self?.playback.currentEpisode?.id.rawValue,
                    isPlaying: self?.playback.state == .playing
                )
            }) {
                guard let self, !Task.isCancelled else {
                    return
                }

                recordListeningHistoryTransition(from: previous, to: activity, modelContext: modelContext)
                previous = activity
            }
        }
    }

    /// A session opens where playback starts and closes where it stops; an
    /// episode change closes the old one at its last flushed position, since
    /// the player's position already belongs to the new episode.
    private func recordListeningHistoryTransition(
        from previous: ListeningHistoryPlaybackActivity?,
        to activity: ListeningHistoryPlaybackActivity,
        modelContext: ModelContext
    ) {
        let previousPlayingID = previous?.isPlaying == true ? previous?.episodeID : nil
        let playingID = activity.isPlaying ? activity.episodeID : nil
        guard previousPlayingID != playingID else {
            return
        }

        if let previousPlayingID {
            if previousPlayingID == activity.episodeID {
                listeningHistory.updateSession(
                    episodeID: previousPlayingID,
                    position: playback.position,
                    duration: sanitizedDuration(playback.duration),
                    closes: true,
                    modelContext: modelContext
                )
            } else {
                listeningHistory.closeOpenSessions(modelContext: modelContext)
            }
        }

        if let playingID, let episode = playback.currentEpisode, episode.id.rawValue == playingID {
            listeningHistory.beginSession(
                episodeID: playingID,
                podcastID: episode.podcastID.rawValue,
                position: playback.position,
                duration: sanitizedDuration(playback.duration ?? episode.duration),
                hadDownload: downloads.record(for: playingID)?.state == .completed,
                modelContext: modelContext
            )
        }
    }

    /// Puts an episode back where a history entry found it: the position
    /// before that listening or Mark Played, unplayed, and its download back
    /// if one was swept since. The download's completion queues ad detection
    /// for an auto-detect show like any other download.
    @discardableResult
    func restoreListeningHistoryEntry(_ entry: ListeningHistoryEntry, modelContext: ModelContext) -> Bool {
        guard let episode = episodeSnapshot(for: entry.episodeID) else {
            return false
        }

        library.updateProgress(
            episodeID: entry.episodeID,
            podcastID: entry.podcastID,
            position: entry.startPosition,
            duration: entry.duration ?? sanitizedDuration(episode.duration),
            modelContext: modelContext
        )
        if isCurrentEpisode(episode) {
            playback.seek(to: entry.startPosition)
        }
        if entry.hadDownload, downloads.record(for: entry.episodeID)?.state != .completed {
            downloads.startDownload(for: episode, modelContext: modelContext)
        }
        return true
    }

    /// An explicit start position bypasses smart resume and the skip-intro
    /// floor.
    func playEpisode(
        _ episode: EpisodeListItemSnapshot,
        at startPosition: TimeInterval? = nil,
        presentsNowPlaying: Bool = true,
        sourcePlaylistID: String? = nil,
        modelContext: ModelContext
    ) throws {
        try play(
            episode,
            source: preferredPlaybackSource(for: episode.episodeID),
            startPosition: startPosition,
            presentsNowPlaying: presentsNowPlaying,
            sourcePlaylistID: sourcePlaylistID,
            modelContext: modelContext
        )
    }

    /// Plays the next episode of the playlist the finished one came from.
    /// The queue only ever holds the rest of that playlist; an item from any
    /// other source (left by an older build's Play Next) is dropped, and an
    /// episode started outside a playlist plays nothing after it.
    @discardableResult
    func advanceToNextQueuedEpisode(modelContext: ModelContext) -> Bool {
        guard let playlistID = currentPlaylistSourceID else {
            // As for an exhausted playlist: the finished episode's played
            // state must land before playback unloads.
            flushPlaybackProgress(modelContext: modelContext)
            return false
        }
        var hadCandidate = false
        var playbackFailureMessage: String?

        while true {
            let item: UpNextQueueItem
            switch upNextQueue.popNext(modelContext: modelContext) {
            case .item(let nextItem):
                item = nextItem
            case .empty:
                flushPlaybackProgress(modelContext: modelContext)
                if hadCandidate {
                    lastPlaybackError = playbackFailureMessage
                        ?? "None of the remaining episodes in this playlist are available to play."
                }
                return false
            case .failure(let message):
                flushPlaybackProgress(modelContext: modelContext)
                lastPlaylistError = upNextQueue.consumeLastErrorMessage() ?? message
                return false
            }

            guard item.sourcePlaylistID == playlistID,
                  let episode = episodeSnapshot(for: item.episodeID)
            else {
                continue
            }
            hadCandidate = true

            do {
                try playEpisode(
                    episode,
                    presentsNowPlaying: false,
                    sourcePlaylistID: item.sourcePlaylistID,
                    modelContext: modelContext
                )
                return true
            } catch {
                playbackFailureMessage = error.localizedDescription
            }
        }
    }

    func handlePlaybackEpisodeFinished(
        _ episode: Episode,
        policy: PlaybackCompletionPolicy,
        modelContext: ModelContext
    ) {
        guard playback.currentEpisode?.id == episode.id else {
            return
        }
        // A finish always saves, even within a second of the last save.
        persistedPlayback = nil
        listeningHistory.recordFinish(
            episodeID: episode.id.rawValue,
            duration: sanitizedDuration(playback.duration ?? episode.duration),
            modelContext: modelContext
        )
        switch policy {
        case .advanceIfQueued:
            let finishedPlaylistID = currentPlaylistSource?.playlistID
            guard !advanceToNextQueuedEpisode(modelContext: modelContext) else {
                return
            }
            if let finishedPlaylistID,
               restartPlaylistFromBeginning(
                   finishedPlaylistID,
                   excluding: episode.id.rawValue,
                   modelContext: modelContext
               ) {
                return
            }
        case .stop:
            flushPlaybackProgress(modelContext: modelContext)
        }

        unloadFinishedPlayback(retainingPresentationFor: episode, modelContext: modelContext)
    }

    /// Loops a playlist whose last queued episode just finished: starts its
    /// first unplayed episode, as Play does, and queues the rest of its
    /// unplayed episodes behind it in rule order, so only what was skipped
    /// or added since plays again. The episode that just finished is left
    /// out even if its played state failed to save; with nothing left,
    /// playback stops.
    private func restartPlaylistFromBeginning(
        _ playlistID: String,
        excluding finishedEpisodeID: String,
        modelContext: ModelContext
    ) -> Bool {
        let episodes = playlistPlaybackCandidates(playlistID, smartLimit: Self.smartPlaylistQueueLimit)
            .filter { $0.episodeID != finishedEpisodeID }
        guard let first = episodes.first else {
            return false
        }
        return playPlaylistEpisodes(
            first,
            in: playlistID,
            presentsNowPlaying: false,
            modelContext: modelContext
        ) {
            Array(episodes.dropFirst())
        }
    }

    @discardableResult
    func replayFinishedPlayback(modelContext: ModelContext) -> Bool {
        guard let finishedPlaybackPresentation else {
            return false
        }

        do {
            try playEpisode(
                finishedPlaybackPresentation.episode,
                presentsNowPlaying: false,
                modelContext: modelContext
            )
            return true
        } catch {
            lastPlaybackError = error.localizedDescription
            return false
        }
    }

    func dismissNowPlayingAndDiscardFinishedPlayback() {
        finishedPlaybackPresentation = nil
        isNowPlayingPresented = false
    }

    private func unloadFinishedPlayback(
        retainingPresentationFor episode: Episode,
        modelContext: ModelContext
    ) {
        nowPlayingProbeMark("playback-finished")
        let episodeSnapshot = currentPlaybackEpisodeSnapshot ?? EpisodeListItemSnapshot(episode: episode)
        if isSceneActive, isNowPlayingPresented {
            finishedPlaybackPresentation = FinishedPlaybackPresentation(episode: episodeSnapshot)
        } else {
            dismissNowPlayingAndDiscardFinishedPlayback()
        }

        unloadPlaybackDeferringBookkeeping(modelContext: modelContext)
    }

    /// Unloads synchronously so the next frame shows the post-playback state. The restore-key clear
    /// and played sweep wait one main-actor turn, not a background queue: neither may be lost on
    /// process death.
    private func unloadPlaybackDeferringBookkeeping(modelContext: ModelContext) {
        playback.unload()
        guard deferredPlaybackTeardownTask == nil else {
            return
        }

        deferredPlaybackTeardownTask = Task { [weak self] in
            self?.finishDeferredPlaybackTeardown(modelContext: modelContext)
        }
    }

    private func finishDeferredPlaybackTeardown(modelContext: ModelContext) {
        deferredPlaybackTeardownTask = nil
        // Replay or a restore may have started a new episode in the meantime;
        // its restore key must survive.
        if playback.currentEpisode == nil {
            playbackRestorePreference.clear(modelContext: modelContext)
            currentPlaylistSourceID = nil
        }
        sweepPlayedDownloadsIfEnabled(modelContext: modelContext)
    }

    /// Generic so `create` and `add` still hand back their summary and count.
    /// A successful mutation clears the store's message, so consuming after
    /// every call is safe.
    @discardableResult
    func performPlaylistMutation<Value>(_ mutation: () -> Value) -> Value {
        let value = mutation()
        if let message = playlists.consumeLastErrorMessage() {
            lastPlaylistError = message
        }
        return value
    }

    @discardableResult
    func deletePlaylist(_ playlistID: String, modelContext: ModelContext) -> Bool {
        let didDelete = performPlaylistMutation { playlists.delete(playlistID, modelContext: modelContext) }
        if didDelete {
            siriMediaDiscovery.deleteDonations(forPlaylistID: playlistID)
        }
        return didDelete
    }

    @discardableResult
    func renamePlaylist(_ playlistID: String, to name: String, modelContext: ModelContext) -> Bool {
        let didRename = performPlaylistMutation { playlists.rename(playlistID, to: name, modelContext: modelContext) }
        if didRename {
            siriMediaDiscovery.deleteDonations(forPlaylistID: playlistID)
        }
        return didRename
    }

    /// Persists the collection order first, so the store only re-sorts to an
    /// order that will survive a relaunch.
    @discardableResult
    func setPlaylistSortOrder(_ sortOrder: PlaylistSortOrder, modelContext: ModelContext) -> Bool {
        guard playlistDisplaySettings.setSortOrder(sortOrder, modelContext: modelContext) else {
            lastPlaylistError = playlistDisplaySettings.lastErrorMessage
            playlistDisplaySettings.clearLastError()
            return false
        }
        playlists.sortOrder = sortOrder
        return true
    }

    @discardableResult
    func setNewPlaylistsSortAcrossShows(_ sortsAcrossShows: Bool, modelContext: ModelContext) -> Bool {
        guard playlistDisplaySettings.setNewPlaylistsSortAcrossShows(sortsAcrossShows, modelContext: modelContext) else {
            lastPlaylistError = playlistDisplaySettings.lastErrorMessage
            playlistDisplaySettings.clearLastError()
            return false
        }
        return true
    }

    /// Starts the playlist's first unplayed episode and keeps the rest of
    /// its first `smartPlaylistQueueLimit` as what plays after it; the
    /// playlist itself is never consumed. The start comes first, so a failed
    /// start leaves the previous playlist's remainder as it was.
    @discardableResult
    func playPlaylist(
        _ playlistID: String,
        presentsNowPlaying: Bool = true,
        modelContext: ModelContext
    ) -> Bool {
        let episodes = playlistPlaybackCandidates(playlistID, smartLimit: Self.smartPlaylistQueueLimit)
        guard let first = episodes.first else {
            lastPlaylistError = Self.nothingToPlayMessage
            return false
        }

        return playPlaylistEpisodes(
            first,
            in: playlistID,
            presentsNowPlaying: presentsNowPlaying,
            modelContext: modelContext
        ) {
            Array(episodes.dropFirst())
        }
    }

    /// "Play from here" by episode: tapping a row means playing that
    /// playlist, so what plays next is the playlist's evaluation in rule
    /// order after the tapped episode, which with those queued after it stays
    /// within `smartPlaylistQueueLimit`. The tapped episode must still be
    /// listed.
    @discardableResult
    func playPlaylistEpisode(
        _ episodeID: String,
        in playlistID: String,
        presentsNowPlaying: Bool = true,
        modelContext: ModelContext
    ) -> Bool {
        let episodes = playlist(playlistID).map { smartPlaylistEvaluation(for: $0).episodes } ?? []
        guard let index = episodes.firstIndex(where: { $0.episodeID == episodeID }) else {
            lastPlaylistError = Self.unavailablePlaylistEpisodeMessage
            return false
        }
        let tapped = episodes[index]
        return playPlaylistEpisodes(
            tapped,
            in: playlistID,
            presentsNowPlaying: presentsNowPlaying,
            modelContext: modelContext
        ) {
            var following: [EpisodeListItemSnapshot] = []
            for episode in episodes[(index + 1)...]
                where episode.episodeID != tapped.episodeID && isSmartPlaylistCandidate(episode) {
                following.append(episode)
                if following.count == Self.smartPlaylistQueueLimit - 1 {
                    break
                }
            }
            return following
        }
    }

    /// Starts `tapped`, then replaces the queued remainder with the episodes
    /// `following` returns, both tagged with the playlist. `following` runs after the
    /// start, so played state reflects the previous episode's final flush. A
    /// failed start leaves the queue untouched.
    private func playPlaylistEpisodes(
        _ tapped: EpisodeListItemSnapshot,
        in playlistID: String,
        presentsNowPlaying: Bool,
        modelContext: ModelContext,
        following: () -> [EpisodeListItemSnapshot]
    ) -> Bool {
        do {
            try playEpisode(
                tapped,
                presentsNowPlaying: presentsNowPlaying,
                sourcePlaylistID: playlistID,
                modelContext: modelContext
            )
        } catch {
            lastPlaybackError = error.localizedDescription
            return false
        }

        guard upNextQueue.clear(modelContext: modelContext),
              upNextQueue.enqueueLast(following(), source: playlistID, modelContext: modelContext)
        else {
            lastPlaylistError = upNextQueue.consumeLastErrorMessage()
            return false
        }
        // After the start, so the save never delays the audio.
        pruneManualOrder(of: playlistID, modelContext: modelContext)
        return true
    }

    /// Whether the playlist's rows can be dragged: a readable rule listing
    /// at least two and at most `ManualPlaylistOrder.capacity` episodes.
    func canReorderPlaylist(_ summary: PlaylistSummary) -> Bool {
        guard summary.rule != nil, !summary.hasUnreadableRule else {
            return false
        }
        return (2...ManualPlaylistOrder.capacity).contains(smartPlaylistEvaluation(for: summary).count)
    }

    /// Saves the listed episodes, with the dragged rows moved, as the
    /// playlist's manual order. Saved IDs that do not match on this device
    /// keep their places, since they may match on another; finished ones and
    /// those past the rule's limit are dropped.
    @discardableResult
    func movePlaylistEpisodes(
        in summary: PlaylistSummary,
        fromOffsets source: IndexSet,
        toOffset destination: Int,
        modelContext: ModelContext
    ) -> Bool {
        guard canReorderPlaylist(summary), var rule = summary.rule else {
            return false
        }
        var episodeIDs = smartPlaylistEvaluation(for: summary).episodes.map(\.episodeID)
        episodeIDs.move(fromOffsets: source, toOffset: destination)

        let savedIDs = rule.manualOrder ?? []
        let droppedIDs = SmartPlaylistEvaluator.finishedEpisodeIDs(savedIDs, rule: rule, library: library)
            .union(SmartPlaylistEvaluator.matchingEpisodeIDs(
                savedIDs,
                rule: rule,
                library: library,
                downloadRecords: downloads.records,
                now: library.newEpisodeReferenceDate
            ))
        let unmatchedIDs = Set(
            savedIDs.filter { !droppedIDs.contains($0) }
                .prefix(ManualPlaylistOrder.capacity - episodeIDs.count)
        )
        let listedIDs = Set(episodeIDs)
        var remainingIDs = episodeIDs[...]
        var manualOrder: [String] = []
        for savedID in savedIDs {
            if unmatchedIDs.contains(savedID) {
                manualOrder.append(savedID)
            } else if listedIDs.contains(savedID), let listedID = remainingIDs.popFirst() {
                manualOrder.append(listedID)
            }
        }
        rule.manualOrder = manualOrder + remainingIDs
        return performPlaylistMutation {
            playlists.setRule(rule, for: summary.playlistID, modelContext: modelContext)
        }
    }

    /// Drops saved manual-order IDs whose episodes are finished, under a rule
    /// that lists none; an emptied order saves as none. The order syncs, so
    /// IDs that fail to match for any other reason stay. Housekeeping: it
    /// waits for the rule's inputs to load, leaves `updatedAt` alone, and
    /// reports no error, since the next call retries.
    func pruneManualOrder(of playlistID: String, modelContext: ModelContext) {
        guard let summary = playlist(playlistID),
              var rule = summary.rule,
              let manualOrder = rule.manualOrder,
              playlistEvaluationInputsLoaded(for: summary)
        else {
            return
        }
        let finishedIDs = SmartPlaylistEvaluator.finishedEpisodeIDs(manualOrder, rule: rule, library: library)
        guard !finishedIDs.isEmpty else {
            return
        }
        rule.manualOrder = manualOrder.filter { !finishedIDs.contains($0) }
        playlists.setRule(rule, for: playlistID, isEdit: false, modelContext: modelContext)
        _ = playlists.consumeLastErrorMessage()
    }

    /// What plays after the current episode: the rest of the playlist it was
    /// started from. Items an older build queued from elsewhere are left out.
    var currentPlaylistRemainder: [UpNextQueueItem] {
        guard let currentPlaylistSourceID else {
            return []
        }
        return upNextQueue.items.filter { $0.sourcePlaylistID == currentPlaylistSourceID }
    }

    func remainingQueuedCount(forPlaylist playlistID: String) -> Int {
        upNextQueue.items.count(where: { $0.sourcePlaylistID == playlistID })
    }

    /// An in-flight download is excluded: restarting it would discard its progress.
    func playlistDownloadAllCandidates(_ playlistID: String) -> [EpisodeListItemSnapshot] {
        playlistPlaybackCandidates(playlistID).filter { downloadMenuState(for: $0) == .available }
    }

    /// The Download All item's enabled state, without touching the disk: any
    /// unplayed, resolvable episode with no download in flight or completed.
    /// The tap-time list above also re-checks completed files on disk.
    /// It stops at the first candidate instead of building the list, which a
    /// No Limit rule can make as long as the library.
    func hasPlaylistDownloadAllCandidates(_ playlistID: String) -> Bool {
        guard let summary = playlist(playlistID) else {
            return false
        }
        return smartPlaylistEvaluation(for: summary).episodes.contains { episode in
            canStartDownloadAll(episode) && isSmartPlaylistCandidate(episode)
        }
    }

    private func canStartDownloadAll(_ episode: EpisodeListItemSnapshot) -> Bool {
        switch downloads.record(for: episode.episodeID)?.state {
        case nil, .paused, .failed, .missing:
            true
        case .downloading, .completed:
            false
        }
    }

    /// `DownloadStore` keeps only the latest start failure and a later success clears it, so the
    /// failures are counted here.
    @discardableResult
    func downloadAllPlaylistEpisodes(_ playlistID: String, modelContext: ModelContext) -> Bool {
        let candidates = playlistDownloadAllCandidates(playlistID)
        var failureCount = 0
        var firstFailureMessage: String?
        for episode in candidates where !downloads.startDownload(for: episode, modelContext: modelContext) {
            failureCount += 1
            if firstFailureMessage == nil {
                firstFailureMessage = downloads.lastErrorMessage(for: episode.episodeID)
            }
        }
        guard failureCount > 0 else {
            return true
        }
        lastPlaylistError = Self.downloadAllFailureMessage(
            failureCount: failureCount,
            candidateCount: candidates.count,
            reason: firstFailureMessage
        )
        return false
    }

    static func downloadAllFailureMessage(failureCount: Int, candidateCount: Int, reason: String?) -> String {
        // Grammar agreement resolves only on the attributed localization path.
        let subject = failureCount == candidateCount
            ? String(AttributedString(localized: "^[\(failureCount) episode](inflect: true)").characters)
            : "\(failureCount) of \(candidateCount) episodes"
        let sentence = "\(subject) could not be downloaded."
        guard let reason else {
            return sentence
        }
        return "\(sentence) \(reason)"
    }

    /// A playlist's episodes, memoized per playlist in the store. The key
    /// reads only the tokens the rule depends on — progress only for a
    /// played-state clause, downloads only for Downloaded Only, the
    /// reference date only for an age clause — so a view calling this
    /// observes nothing else. Empty for an unreadable rule.
    func smartPlaylistEvaluation(for summary: PlaylistSummary) -> SmartPlaylistEvaluation {
        guard let rule = summary.rule else {
            return .empty
        }

        let key = SmartPlaylistEvaluationKey(
            ruleJSON: summary.ruleJSON ?? rule.encodedJSON(),
            episodeRevision: library.episodeSearchCorpusRevision,
            progressRevision: rule.readsProgress ? library.progressChangeRevision : nil,
            downloadsRevision: rule.downloadedOnly ? downloads.recordsRevision : nil,
            referenceDate: rule.maximumAgeDays == nil ? nil : library.newEpisodeReferenceDate
        )
        return playlists.smartEvaluations.evaluation(for: summary.playlistID, key: key) {
            SmartPlaylistEvaluator.make(
                rule: rule,
                library: library,
                downloadRecords: downloads.records,
                now: library.newEpisodeReferenceDate
            )
        }
    }

    /// The most episodes one Play or play-from-here takes from a playlist
    /// (the largest Limit preset): a No Limit rule can list the whole
    /// library, and every remainder edit refetches every queued row. The list itself and Download All stay uncapped.
    static let smartPlaylistQueueLimit = 100

    private static let nothingToPlayMessage = "Nothing to play. Every episode in this playlist is played or unavailable."
    private static let unavailablePlaylistEpisodeMessage = "This episode is no longer available."

    func playlist(_ playlistID: String) -> PlaylistSummary? {
        playlists.playlists.first { $0.playlistID == playlistID }
    }

    /// The playlist's unplayed episodes in rule order, stopping after
    /// `smartLimit` of them.
    private func playlistPlaybackCandidates(
        _ playlistID: String,
        smartLimit: Int? = nil
    ) -> [EpisodeListItemSnapshot] {
        guard let summary = playlist(playlistID) else {
            return []
        }
        var candidates: [EpisodeListItemSnapshot] = []
        for episode in smartPlaylistEvaluation(for: summary).episodes where isSmartPlaylistCandidate(episode) {
            candidates.append(episode)
            if candidates.count == smartLimit {
                break
            }
        }
        return candidates
    }

    func hasPlaylistPlaybackCandidates(_ playlistID: String) -> Bool {
        guard let summary = playlist(playlistID) else {
            return false
        }
        return smartPlaylistEvaluation(for: summary).episodes.contains { isSmartPlaylistCandidate($0) }
    }

    /// The count a collection row shows: the playlist's memoized evaluation.
    func playlistEpisodeCount(for summary: PlaylistSummary) -> Int {
        smartPlaylistEvaluation(for: summary).count
    }

    /// Whether the stores a playlist's rule reads have loaded, so its
    /// evaluation is not an empty startup result.
    func playlistEvaluationInputsLoaded(for summary: PlaylistSummary) -> Bool {
        libraryEpisodesLoaded && (summary.rule?.downloadedOnly != true || downloadRecordsLoaded)
    }

    /// The count a collection row shows: the live count once the rule's
    /// inputs load, until then the count from the last launch, else nil.
    func playlistDisplayedEpisodeCount(for summary: PlaylistSummary) -> Int? {
        if let snapshot = liveOrRecordedPlaylistSnapshot(for: summary) {
            return snapshot.count
        }
        return playlistCountSnapshots.snapshot(for: summary.playlistID, ruleJSON: snapshotRuleJSON(summary))?.count
    }

    /// Whether a collection row draws as playable; true while nothing is
    /// known, so no playlist greys out while loading.
    func playlistDisplayedHasUnplayedEpisodes(_ summary: PlaylistSummary) -> Bool {
        if let snapshot = liveOrRecordedPlaylistSnapshot(for: summary) {
            return snapshot.hasUnplayedEpisodes
        }
        return playlistCountSnapshots.snapshot(for: summary.playlistID, ruleJSON: snapshotRuleJSON(summary))?
            .hasUnplayedEpisodes ?? true
    }

    /// The live figures, saved for the next launch; nil until they're known.
    private func liveOrRecordedPlaylistSnapshot(for summary: PlaylistSummary) -> PlaylistCountSnapshotStore.Snapshot? {
        guard playlistEvaluationInputsLoaded(for: summary) else {
            return nil
        }
        let snapshot = PlaylistCountSnapshotStore.Snapshot(
            ruleJSON: snapshotRuleJSON(summary),
            count: playlistEpisodeCount(for: summary),
            hasUnplayedEpisodes: hasPlaylistPlaybackCandidates(summary.playlistID)
        )
        playlistCountSnapshots.record(
            snapshot,
            for: summary.playlistID,
            listedPlaylistIDs: Set(playlists.playlists.map(\.playlistID))
        )
        return snapshot
    }

    private func snapshotRuleJSON(_ summary: PlaylistSummary) -> String {
        summary.ruleJSON ?? summary.rule?.encodedJSON() ?? ""
    }

    /// A position at the end counts as played too, so a Played rule has nothing to play.
    private func isSmartPlaylistCandidate(_ episode: EpisodeListItemSnapshot) -> Bool {
        !library.progressSummary(for: episode).isCompleted
    }

    /// Dynamic enclosure URLs can return a different audio assembly per request, so a completed
    /// download, the copy transcripts and ad analyses describe, wins over streaming.
    private func preferredPlaybackSource(for episodeID: String) -> EpisodePlaybackSource {
        guard let record = downloads.record(for: episodeID),
              record.state == .completed,
              downloads.downloadedFileExists(for: record)
        else {
            return .stream
        }
        return .downloaded(record)
    }

    func episodeSnapshot(for episodeID: String) -> EpisodeListItemSnapshot? {
        if let episode = library.episode(with: episodeID) {
            return episode
        }

        guard let downloadRecord = downloads.record(for: episodeID) else {
            return nil
        }

        return EpisodeListItemSnapshot(
            downloadRecord: downloadRecord,
            podcastCache: library.podcastCache(for: downloadRecord.podcastID)
        )
    }

    /// Uses the download only when its trusted hash matches the transcript's source: a different
    /// audio assembly cannot be realigned by any seek.
    func playEpisode(
        _ episode: EpisodeListItemSnapshot,
        at startPosition: TimeInterval?,
        matchingSourceSHA256 sourceSHA256: String,
        presentsNowPlaying: Bool = true,
        autoplay: Bool = true,
        modelContext: ModelContext
    ) throws {
        let source: EpisodePlaybackSource
        if TranscriptSourceAlignment.downloadMatchesTranscript(
            trustedDownloadSHA256: downloads.completedSourceIdentity(for: episode.episodeID)?.sha256,
            documentSHA256: sourceSHA256
        ), let downloadRecord = downloads.record(for: episode.episodeID) {
            source = .downloaded(downloadRecord)
        } else {
            source = preferredPlaybackSource(for: episode.episodeID)
        }
        try play(
            episode,
            source: source,
            startPosition: startPosition,
            presentsNowPlaying: presentsNowPlaying,
            autoplay: autoplay,
            modelContext: modelContext
        )
    }

    func playDownloadedEpisode(
        _ episode: EpisodeListItemSnapshot,
        downloadRecord: EpisodeDownloadRecord,
        modelContext: ModelContext
    ) throws {
        try play(episode, source: .downloaded(downloadRecord), modelContext: modelContext)
    }

    @discardableResult
    func unsubscribe(
        feedURL: String,
        modelContext: ModelContext,
        clearListeningHistory: Bool = false
    ) async -> PodcastUnsubscribeOutcome {
        lastUnsubscribeErrorMessage = nil
        let podcastID = PodcastID(rawValue: feedURL)
        if playback.currentEpisode?.podcastID == podcastID {
            // The position since the last periodic flush must land before unload discards it,
            // unless the history is being cleared.
            if !clearListeningHistory {
                _ = flushPlaybackProgress(modelContext: modelContext)
            }
            dismissNowPlayingAndDiscardFinishedPlayback()
            playback.unload()
            playbackRestorePreference.clear(modelContext: modelContext)
            currentPlaylistSourceID = nil
        }

        // Captured before the authoritative delete clears the feed's cache;
        // the voice-boost sweep needs the episode IDs afterwards.
        let episodeIDs = library.episodes(forPodcastID: feedURL).map(\.episodeID)

        // The authoritative subscription delete runs first: a failure there
        // must leave a still-subscribed feed with its sidecars intact.
        await library.unsubscribe(
            feedURL: feedURL,
            modelContext: modelContext,
            clearListeningHistory: clearListeningHistory
        )
        guard !library.isActivelySubscribed(to: feedURL) else {
            let message = library.lastErrorMessage
                ?? "Unable to remove this podcast."
            lastUnsubscribeErrorMessage = message
            return .failed(message: message)
        }

        // Sidecar cleanup is best-effort once the subscription is gone.
        var sidecarErrorMessage: String?
        if clearListeningHistory {
            listeningHistory.clear(forPodcastID: feedURL, modelContext: modelContext)
        }
        if !upNextQueue.removeAll(forPodcastID: feedURL, modelContext: modelContext) {
            sidecarErrorMessage = upNextQueue.lastErrorMessage
        }
        adFreePass.removeItems(
            forPodcastID: feedURL,
            episodeIDs: Set(episodeIDs),
            modelContext: modelContext
        )
        // Downloads are destroyed only after the delete is confirmed — files
        // cannot be rolled back, and dynamic enclosures mean a re-download
        // may not be byte-identical — and route through the transcription
        // hook like every other download-deletion path.
        do {
            try downloadCleanup.deleteDownloads(forPodcastID: feedURL, modelContext: modelContext)
        } catch {
            sidecarErrorMessage = sidecarErrorMessage ?? error.localizedDescription
        }
        if let unsubscribeSidecarCleanupOverride {
            do {
                try unsubscribeSidecarCleanupOverride(feedURL, episodeIDs, modelContext)
            } catch {
                sidecarErrorMessage = sidecarErrorMessage ?? error.localizedDescription
            }
        } else {
            do {
                try adAnalyses.deleteAnalyses(forPodcastID: feedURL, modelContext: modelContext)
                try transcriptAnalyses.deleteAnalyses(forPodcastID: feedURL, modelContext: modelContext)
                try transcriptions.deleteTranscripts(forPodcastID: feedURL, modelContext: modelContext)
            } catch {
                sidecarErrorMessage = sidecarErrorMessage ?? error.localizedDescription
            }
            if !podcastEpisodeListSettings.removePreferences(
                forPodcastID: feedURL,
                modelContext: modelContext
            ) {
                sidecarErrorMessage = sidecarErrorMessage ?? podcastEpisodeListSettings.lastErrorMessage
            }
            if !downloadSettings.removePreferences(
                forPodcastID: feedURL,
                modelContext: modelContext
            ) {
                sidecarErrorMessage = sidecarErrorMessage ?? downloadSettings.lastErrorMessage
            }
            if !playbackSettings.removeVoiceBoostPreferences(
                forEpisodeIDs: episodeIDs,
                modelContext: modelContext
            ) {
                sidecarErrorMessage = sidecarErrorMessage ?? playbackSettings.lastErrorMessage
            }
        }
        let warning = sidecarErrorMessage.map {
            "The podcast was removed, but some of its stored data could not be cleaned up: \($0)"
        }
        lastUnsubscribeErrorMessage = warning
        siriMediaDiscovery.deleteDonations(forPodcastID: feedURL)
        return .removed(warning: warning)
    }

    func loadLocalTranscriptionState(modelContext: ModelContext) {
        transcriptionModels.load(modelContext: modelContext)
        transcriptionEngineSettings.load(modelContext: modelContext)
        transcriptions.load(modelContext: modelContext)
        adAnalyses.load(modelContext: modelContext)
        transcriptAnalyses.load(modelContext: modelContext)
        transcriptIntelligence.load(modelContext: modelContext)
        // A device run the last process left dispatched resumes here; the
        // scene-activation call can fire before this load and find nothing.
        transcriptAnalysisQueue.resumeInterruptedRuns(modelContext: modelContext)
        refreshPlaybackSkipZonesForCurrentEpisode()
        Task { [appleSpeechAssets] in
            await appleSpeechAssets.refresh()
        }
    }

    @discardableResult
    func installTranscriptionModel() -> Bool {
        guard !transcriptions.hasActiveJob else {
            transcriptionModels.failAccurate("Finish or cancel the active transcript before installing the speech model.")
            return false
        }
        return transcriptionModels.installAccurateModel()
    }

    func cancelTranscriptionModelInstall() {
        transcriptionModels.cancelAccurateInstall()
    }

    func checkTranscriptionModel() {
        transcriptionModels.checkAccurateModel()
    }

    @discardableResult
    func repairTranscriptionModel() -> Bool {
        guard !transcriptions.hasActiveJob else {
            transcriptionModels.failAccurate("Finish or cancel the active transcript before repairing the speech model.")
            return false
        }
        return transcriptionModels.repairAccurateModel()
    }

    func deleteTranscriptionModel() {
        guard !transcriptions.hasActiveJob else {
            transcriptionModels.failAccurate("Finish or cancel the active transcript before deleting the speech model.")
            return
        }

        Task {
            await transcriptions.unloadRuntime()
            transcriptionModels.deleteAccurateModel()
        }
    }

    func transcribeDownloadedEpisode(
        _ episode: EpisodeListItemSnapshot,
        downloadRecord: EpisodeDownloadRecord,
        modelContext: ModelContext
    ) {
        guard let localFileURL = downloads.localFileURL(for: downloadRecord),
              downloads.downloadedFileExists(for: downloadRecord)
        else {
            try? downloads.markDownloadedFileMissing(downloadRecord, modelContext: modelContext)
            return
        }

        let reservation: EpisodeTranscriptionWorkCoordinator.LocalReservation
        switch transcriptions.reserveLocalWork(for: episode.episodeID) {
        case .success(let value):
            reservation = value
        case .failure:
            return
        }

        Task {
            await transcribeDownloadedEpisodeResolvingEngine(
                episode,
                downloadRecord: downloadRecord,
                localFileURL: localFileURL,
                localReservation: reservation,
                modelContext: modelContext
            )
        }
    }

    func requestTranscriptForCurrentEpisode(modelContext: ModelContext) {
        guard let episode = currentPlaybackEpisodeSnapshot else {
            return
        }
        transcriptionRequests.start(
            episode: episode,
            modelContext: modelContext,
            prepareBackgroundSession: { [weak self] in
                self?.armTranscriptGenerationBackgroundSessionIfNeeded(episodeTitle: episode.title)
            }
        )
    }

    /// Apple-preferred Generate runs are foreground-only, including their
    /// Whisper fallback. Otherwise, one system card at a time: an armed
    /// ad-free drain keeps its card and Generate stays lifecycle-managed
    /// instead of competing for a second continued-processing task.
    private func armTranscriptGenerationBackgroundSessionIfNeeded(episodeTitle: String) {
        guard !transcriptionEngineSettings.prefersAppleSpeech,
              !transcriptGenerationBackgroundSession.isArmed,
              !adFreePassBackgroundSession.isArmed,
              !analysisTaskArbiter.isAnalysisCardArmed
        else {
            return
        }

        transcriptGenerationBackgroundSession.arm(episodeTitle: episodeTitle)
    }

    func dismissTranscriptionRequest(id: UUID) {
        transcriptionRequests.dismiss(id: id)
    }

    private func transcribeDownloadedEpisodeResolvingEngine(
        _ episode: EpisodeListItemSnapshot,
        downloadRecord: EpisodeDownloadRecord,
        localFileURL: URL,
        localReservation: EpisodeTranscriptionWorkCoordinator.LocalReservation,
        modelContext: ModelContext
    ) async {
        defer {
            transcriptions.releaseLocalWork(localReservation)
        }
        // Fresh Generate runs follow the global engine preference. An
        // interrupted Whisper checkpoint remains on Whisper so Resume keeps
        // its promise.
        let resolver = EpisodeTranscriptionPlanResolver(
            transcriptionModels: transcriptionModels,
            appleSpeechAssets: appleSpeechAssets,
            prefersRevocationDurableEngine: !transcriptionEngineSettings.prefersAppleSpeech
                || transcriptions.hasResumableWhisperCheckpoint(for: episode.episodeID)
        )
        do {
            let plan = try await resolver.resolve(
                requestedEngine: .productDefault,
                podcastLanguageCode: podcastLanguageCode(forPodcastID: episode.podcastID)
            )
            if plan.runEngine == .appleSpeech {
                requestLocalNotificationAuthorizationIfNeeded()
            }
            transcriptions.startTranscription(
                episode,
                downloadRecord: downloadRecord,
                localFileURL: localFileURL,
                engine: plan.runEngine,
                modelIdentity: plan.modelIdentity,
                languageCode: plan.languageCode,
                runLanguageCode: plan.runLanguageCode,
                localReservation: localReservation,
                modelContext: modelContext
            )
        } catch {
            transcriptions.load(modelContext: modelContext)
            transcriptionModels.fail(error.localizedDescription)
        }
    }

    func podcastLanguageCode(forPodcastID podcastID: String) -> String? {
        library.podcastCache(for: podcastID)?.languageCode
    }

    func improveTranscriptWithAppleSpeech(episodeID: String, modelContext: ModelContext) {
        guard let episode = library.episode(with: episodeID),
              let downloadRecord = downloads.record(for: episodeID),
              downloadRecord.state == .completed,
              let localFileURL = downloads.localFileURL(for: downloadRecord),
              downloads.downloadedFileExists(for: downloadRecord)
        else {
            return
        }

        requestLocalNotificationAuthorizationIfNeeded()
        transcriptImprovement.start(
            episode: episode,
            downloadRecord: downloadRecord,
            localFileURL: localFileURL,
            podcastLanguageCode: podcastLanguageCode(forPodcastID: episode.podcastID),
            modelContext: modelContext
        )
    }

    func cancelEpisodeTranscription(episodeID: String, modelContext: ModelContext) {
        transcriptions.cancelTranscription(episodeID: episodeID, modelContext: modelContext)
    }

    func deleteEpisodeTranscript(episodeID: String, modelContext: ModelContext) {
        adAnalyses.deleteAnalysis(episodeID: episodeID, modelContext: modelContext)
        transcriptAnalyses.deleteAnalysis(episodeID: episodeID, modelContext: modelContext)
        transcriptions.deleteTranscript(episodeID: episodeID, modelContext: modelContext)
    }

    func analyzeEpisodeTranscript(_ document: EpisodeTranscriptDocument, modelContext: ModelContext) {
        adAnalyses.startAnalysis(
            transcript: document,
            transcriptState: transcriptions.record(for: document.episodeID)?.state,
            presentsKeyScreen: true,
            modelContext: modelContext
        )
    }

    func deleteEpisodeAdAnalysis(episodeID: String, modelContext: ModelContext) {
        adAnalyses.deleteAnalysis(episodeID: episodeID, modelContext: modelContext)
    }

    // MARK: - Chapters & Summary (transcript analysis)

    func generateChaptersAndSummary(episodeID: String, modelContext: ModelContext) {
        transcriptAnalysisQueue.generate(episodeID: episodeID, modelContext: modelContext)
    }

    func resumeInterruptedTranscriptAnalyses(modelContext: ModelContext) {
        transcriptAnalysisQueue.resumeInterruptedRuns(modelContext: modelContext)
    }

    /// Generate's route check before the disclosure, made without a
    /// request: with no key for Chapters & Summary and no trial route on
    /// this build, or a cached trial status that already refuses, the key
    /// screen opens instead and this returns true. Otherwise the run's own
    /// route resolution decides.
    func presentChaptersSummaryKeyScreenIfNoRoute() -> Bool {
        guard effectiveAnalysisProvider(for: .chaptersSummary) == nil,
              !AnalysisProvider.allCases.contains(where: analysisKeys.lastReadFailed)
        else {
            return false
        }
        // A used-up trial stays used up; a paused month only while the
        // status is fresh, since the next month lifts it.
        let cached = analysisTrialStatus.status
        let isFresh = analysisTrialStatus.fetchedAt.map {
            (0..<AnalysisTrialStatusCache.timeToLive).contains(Date.now.timeIntervalSince($0))
        } ?? false
        let reason: AnalysisKeyRequiredReason
        if !analysisRoutes.isTrialRouteConfigured {
            reason = .proxyUnavailable
        } else if isFresh, let cached, cached.mode == .trial, cached.monthPaused {
            reason = .trialPaused
        } else if (cached?.trialStatus ?? analysisKeyNotice.trialStatus) == .exhausted {
            reason = .trialExhausted
        } else {
            return false
        }
        presentAnalysisKeyRequired(feature: .chaptersSummary, reason: reason)
        return true
    }

    private func makeChaptersSummaryProducer() -> ChaptersSummaryRunProducer {
        ChaptersSummaryRunProducer(dependencies: ChaptersSummaryRunProducer.Dependencies(
            resolve: { [analysisRoutes] resumingRunID in
                await analysisRoutes.resolve(feature: .chaptersSummary, resumingRunID: resumingRunID)
            },
            runs: analysisRuns,
            makeTransport: { [analysisTransports] resolution, runID, observer throws(AnalysisTransportFactoryError) in
                try analysisTransports.makeTransport(for: resolution, runID: runID, observer: observer)
            },
            session: analysisExecutionSession,
            recordUsage: { [analysisUsage] provider, inputTokens, outputTokens, runID, modelContext in
                analysisUsage.record(
                    provider: provider,
                    feature: .chaptersSummary,
                    inputTokens: inputTokens,
                    outputTokens: outputTokens,
                    at: .now,
                    runID: runID,
                    modelContext: modelContext
                )
            },
            presentKeyRequired: { [weak self] reason in
                self?.presentAnalysisKeyRequired(feature: .chaptersSummary, reason: reason)
            },
            refreshTrialStatus: { [analysisTrialStatus] in
                Task {
                    _ = await analysisTrialStatus.status(forceRefresh: true)
                }
            },
            keyRemoval: { [analysisTransports] runID in
                analysisTransports.keyRemoval(runID: runID)
            }
        ))
    }

    var currentAdFreePassPresentation: EpisodeAdFreePassPresentation {
        if let adFreePassPresentationOverride {
            return adFreePassPresentationOverride
        }

        return adFreePass.presentation(
            for: currentPlaybackEpisodeSnapshot,
            downloads: downloads,
            transcriptionModels: transcriptionModels,
            appleSpeechAssets: appleSpeechAssets,
            transcriptions: transcriptions,
            adAnalyses: adAnalyses,
            currentZoneCount: playback.skipZones.count
        )
    }

    func startOrContinueAdFreePassForCurrentEpisode(
        modelContext: ModelContext,
        transcriptionEngine: AdFreePassTranscriptionEngine = .productDefault
    ) {
        guard let episode = currentPlaybackEpisodeSnapshot else {
            return
        }

        startAdFreePass(for: episode, modelContext: modelContext, transcriptionEngine: transcriptionEngine)
    }

    /// `presentsKeyScreen` is false only when the app restarts the pass
    /// itself (an environmental resume), so a key-required end stays silent.
    func startAdFreePass(
        for episode: EpisodeListItemSnapshot,
        modelContext: ModelContext,
        transcriptionEngine: AdFreePassTranscriptionEngine = .productDefault,
        presentsKeyScreen: Bool = true
    ) {
        adFreePass.enqueue(
            episode: episode,
            origin: .manual,
            context: adFreePassEnqueueContext,
            modelContext: modelContext,
            transcriptionEngine: transcriptionEngine,
            podcastLanguageCode: podcastLanguageCode(forPodcastID: episode.podcastID),
            presentsKeyScreen: presentsKeyScreen,
            prepareBackgroundSession: { [weak self] in
                self?.armAdFreePassBackgroundSessionIfNeeded(episodeTitle: episode.title)
            },
            refreshSkipZones: { [weak self] in
                await self?.skipZones.zoneCountAfterPass(for: episode) ?? 0
            }
        )
    }

    /// Queues again the passes a finished drain listed as failed.
    func retryFailedAdFreePasses(episodeIDs: [String], modelContext: ModelContext) {
        for episodeID in episodeIDs {
            guard let episode = episodeSnapshot(for: episodeID) else {
                continue
            }
            startAdFreePass(for: episode, modelContext: modelContext)
        }
    }

    /// Queues again, when nothing else is queued, ad detection that failed
    /// within the last day for a reason a later attempt can fix (a timeout,
    /// an unreachable provider, an interrupted run): at most twice per
    /// episode per launch, so a lasting failure can't spend the key's quota.
    func retryTransientAdDetectionFailures(modelContext: ModelContext) {
        Task { [weak self] in
            await self?.ensurePlaybackDependenciesLoaded(modelContext: modelContext)
            self?.enqueueTransientAdDetectionRetries(modelContext: modelContext)
        }
    }

    private static let transientAdDetectionFailures: Set<EpisodeAnalysisFailureKind> = [
        .timedOut, .serviceUnavailable, .providerUnavailable, .interrupted
    ]
    private static let maximumAutomaticAdDetectionRetries = 2

    private func enqueueTransientAdDetectionRetries(modelContext: ModelContext) {
        guard adFreePass.queueState == .idle,
              adFreePass.activeEpisodeID == nil,
              adFreePass.queueItems.isEmpty
        else {
            return
        }

        let cutoff = Date.now.addingTimeInterval(-86_400)
        for record in adAnalyses.records where record.state == .failed && record.updatedAt > cutoff {
            guard let kind = record.failureKind,
                  Self.transientAdDetectionFailures.contains(kind)
            else {
                continue
            }
            let retries = automaticAdDetectionRetries[record.episodeID, default: 0]
            guard retries < Self.maximumAutomaticAdDetectionRetries,
                  let episode = episodeSnapshot(for: record.episodeID)
            else {
                continue
            }
            automaticAdDetectionRetries[record.episodeID] = retries + 1
            AutoDetectAdsLog.record(
                "retrying transient failure episodeID=\(record.episodeID) kind=\(kind.rawValue) retry=\(retries + 1)"
            )
            adFreePass.enqueue(
                episode: episode,
                origin: .auto,
                context: adFreePassEnqueueContext,
                modelContext: modelContext,
                podcastLanguageCode: podcastLanguageCode(forPodcastID: episode.podcastID),
                refreshSkipZones: { [weak self] in
                    await self?.skipZones.zoneCountAfterPass(for: episode) ?? 0
                }
            )
        }
    }

    func cancelAdFreePass(for episode: EpisodeListItemSnapshot, modelContext: ModelContext) {
        guard adFreePass.activeEpisodeID == episode.episodeID else {
            adFreePass.removePendingItem(episodeID: episode.episodeID, modelContext: modelContext)
            return
        }

        adFreePass.cancelActivePass()
        if downloads.record(for: episode.episodeID)?.state == .downloading {
            downloads.cancelDownload(episodeID: episode.episodeID, modelContext: modelContext)
        }
    }

    /// Read at each decision about unattended queue work, never kept.
    @ObservationIgnored var isLowPowerModeEnabled: @MainActor () -> Bool = {
        ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    @ObservationIgnored var unattendedQueueWorkPlaybackStateOverride: PlaybackState?
    @ObservationIgnored var unattendedQueueWorkObservationTask: Task<Void, Never>?

    func armBackgroundContinuationForActiveQueue() {
        guard adFreePass.queueState == .running,
              !adFreePassBackgroundSession.isArmed,
              let activeItem = adFreePass.activeItem
        else {
            return
        }

        armAdFreePassBackgroundSessionIfNeeded(episodeTitle: activeItem.episode.title)
        adFreePass.republishCurrentStage()
    }

    func restoreAdFreePassQueue(modelContext: ModelContext) {
        adFreePass.restorePersistedQueue(
            resolveEpisode: { [library] episodeID in
                library.episode(with: episodeID)
            },
            context: adFreePassEnqueueContext,
            modelContext: modelContext,
            podcastLanguageCode: { [weak self] podcastID in
                self?.podcastLanguageCode(forPodcastID: podcastID)
            },
            refreshSkipZones: { [weak self] episode in
                await self?.skipZones.zoneCountAfterPass(for: episode) ?? 0
            }
        )
    }

    func resumeEnvironmentalAdFreePassIfNeeded(modelContext: ModelContext) {
        adFreePass.handleForegroundReturn()

        if adFreePass.isQueuePausedForEnvironmentalInterrupt {
            adFreePass.resumeQueueForEnvironmentalAutoResume()
            return
        }

        guard adFreePass.activeEpisodeID == nil,
              adFreePass.queueState == .idle,
              adFreePass.queueItems.isEmpty,
              let episode = currentPlaybackEpisodeSnapshot,
              transcriptions.hasEnvironmentalInterruptionPending(for: episode.episodeID)
        else {
            return
        }

        startAdFreePass(for: episode, modelContext: modelContext, presentsKeyScreen: false)
    }

    func detectAdsMenuState(for episode: EpisodeListItemSnapshot) -> EpisodeDetectAdsMenuState {
        EpisodeDetectAdsMenuState(
            queueStatus: adFreePass.queueStatus(for: episode.episodeID),
            hasCurrentCompletedAnalysis: adFreePass.hasCurrentCompletedAnalysis(
                for: episode.episodeID,
                transcriptions: transcriptions,
                adAnalyses: adAnalyses
            ),
            isAnalysisAttached: isAdAnalysisAttached(for: episode.episodeID)
        )
    }

    func downloadMenuState(for episode: EpisodeListItemSnapshot) -> EpisodeDownloadMenuState {
        guard let record = downloads.record(for: episode.episodeID) else {
            return .available
        }

        switch record.state {
        case .downloading:
            return .downloading
        case .completed:
            return downloads.downloadedFileExists(for: record) ? .downloaded : .available
        case .paused, .failed, .missing:
            return .available
        }
    }

    private func armAdFreePassBackgroundSessionIfNeeded(episodeTitle: String) {
        guard !adFreePassBackgroundSession.isArmed else {
            return
        }
        guard !analysisTaskArbiter.isAnalysisCardArmed else {
            AdFreePassBackgroundRunLog.record("arm skipped reason=analysisHoldsCard")
            return
        }

        adFreePassBackgroundSession.arm(
            episodeTitle: episodeTitle,
            cancellationSource: adFreePass.cancellationSource
        )
        requestLocalNotificationAuthorizationIfNeeded()
    }

    private func requestLocalNotificationAuthorizationIfNeeded() {
        Task { [adFreePassNotificationCenter] in
            guard await adFreePassNotificationCenter.authorizationStatus() == .notDetermined else {
                return
            }
            await adFreePassNotificationCenter.requestProvisionalAuthorization()
        }
    }

    private func scheduleAdFreePassCompletionNotificationIfNeeded(
        terminal: AdFreePassQueueTerminalOutcome,
        wasCardArmed: Bool
    ) {
        let scheduler = AdFreePassCompletionNotificationScheduler(center: adFreePassNotificationCenter)
        let outcomes = adFreePass.drainOutcomes
        let isSceneActive = isAppOnScreen
        // A held item is quiet only when no card ended with it: the system
        // posts its own banner for an ended card, and the pause answers it.
        let isHoldingUnattendedItem = adFreePass.isHoldingUnattendedItem && !wasCardArmed
        Task {
            await scheduler.scheduleIfNeeded(
                terminal: terminal,
                outcomes: outcomes,
                isSceneActive: isSceneActive,
                isHoldingUnattendedItem: isHoldingUnattendedItem
            )
        }
    }

    private func scheduleTranscriptionInterruptedNotificationIfNeeded(
        episodeID: String,
        restoredPriorTranscript: Bool
    ) {
        guard adFreePass.queueStatus(for: episodeID) != .running else {
            return
        }

        let content = TranscriptionInterruptedNotificationContent(
            episodeTitle: library.episode(with: episodeID)?.title,
            restoredPriorTranscript: restoredPriorTranscript
        )
        let scheduler = TranscriptionInterruptedNotificationScheduler(
            center: adFreePassNotificationCenter
        )
        let isSceneActive = isAppOnScreen
        Task {
            await scheduler.scheduleIfNeeded(
                content: content,
                isSceneActive: isSceneActive
            )
        }
    }

    func refreshPlaybackSkipZonesForCurrentEpisode() {
        skipZones.refreshForCurrentEpisode()
        chapters.refreshForCurrentEpisode()
    }

    func seekCurrentEpisode(
        toChapter chapter: EpisodeChapter,
        in list: PlaybackChapterList,
        modelContext: ModelContext
    ) {
        guard let episode = playback.currentEpisode else {
            return
        }
        let episodeID = episode.id.rawValue

        if case .generated(let transcriptSourceSHA256) = list.source {
            let downloadRecord = downloads.record(for: episodeID)
            let alignment = TranscriptSourceAlignment.resolve(
                documentSHA256: transcriptSourceSHA256,
                trustedDownloadSHA256: downloads.completedSourceIdentity(for: episodeID)?.sha256,
                downloadFileURL: downloadRecord.flatMap(downloads.localFileURL(for:)),
                playerItemURL: playback.currentItemSourceIdentity?.assetURL
            )
            if case .mismatched(canSwitchToTranscribedCopy: true) = alignment,
               let snapshot = episodeSnapshot(for: episodeID) {
                do {
                    try playEpisode(
                        snapshot,
                        at: chapter.startTime,
                        matchingSourceSHA256: transcriptSourceSHA256,
                        presentsNowPlaying: false,
                        autoplay: playback.state == .playing,
                        modelContext: modelContext
                    )
                } catch {
                    lastPlaybackError = error.localizedDescription
                }
                return
            }
        }

        playback.seek(to: chapter.startTime, intent: .chapter)
    }

    func waitForSkipZoneRefresh() async {
        await skipZones.waitForRefresh()
    }

    func waitForChapterRefresh() async {
        await chapters.waitForRefresh()
    }

    func undoLastAutoSkip() {
        skipZones.undoLastAutoSkip()
    }

    func interruptActiveTranscriptionForLifecycleExit(modelContext: ModelContext) {
        guard adFreePass.ownsUnattendedActiveTranscription else {
            transcriptionRequests.prepareForLifecycleExit(modelContext: modelContext)
            return
        }
        guard !unattendedQueueWorkPolicy.allowsUnattendedWork else {
            return
        }
        adFreePass.holdActiveItemForLifecycle(modelContext: modelContext)
    }

    /// Called from `didFinishLaunching`: background launches never build a
    /// scene, so the charging task cannot wait for the root view.
    func registerChargingCatchUp(modelContext: ModelContext) {
        chargingCatchUp.startWork = { [weak self] in
            guard let self else {
                return
            }
            // Restores the persisted queue and starts its drain when idle.
            await self.ensurePlaybackSurfaceHydrated(modelContext: modelContext)
            if self.adFreePass.isQueuePausedForEnvironmentalInterrupt {
                self.adFreePass.resumeQueueForEnvironmentalAutoResume()
            }
        }
        // Like a card expiration, the plain interrupt for every origin: the
        // drain is cancelled first, so its item stays queued and no other starts.
        chargingCatchUp.onExpiration = { [weak self] in
            self?.adFreePass.cancellationSource.cancel(reason: .sessionExpiration)
            self?.adFreePass.cancelActiveAnalysisRun(reason: .expiration)
            self?.transcriptionRequests.prepareForLifecycleExit(modelContext: modelContext)
        }
        chargingCatchUp.register()
    }

    /// A card expiration takes the plain interrupt for every origin: the
    /// session cancels the drain first, which is never a hold.
    func configureBackgroundSessionExpirations(modelContext: ModelContext) {
        adFreePassBackgroundSession.onExpiration = { [weak self] in
            self?.adFreePass.cancelActiveAnalysisRun(reason: .expiration)
            self?.transcriptionRequests.prepareForLifecycleExit(modelContext: modelContext)
        }
        transcriptGenerationBackgroundSession.onExpiration = { [weak self] in
            self?.transcriptionRequests.prepareForLifecycleExit(modelContext: modelContext)
        }
    }

    func deleteDownload(_ record: EpisodeDownloadRecord, modelContext: ModelContext) {
        downloadCleanup.deleteDownload(record, modelContext: modelContext)
    }

    func deleteDownloads(_ records: [EpisodeDownloadRecord], modelContext: ModelContext) {
        downloadCleanup.deleteDownloads(records, modelContext: modelContext)
    }

    func deleteAllDownloads(modelContext: ModelContext) {
        downloadCleanup.deleteAllDownloads(modelContext: modelContext)
    }

    func deleteCompletedDownloads(forPodcastID podcastID: String, modelContext: ModelContext) throws {
        try downloadCleanup.deleteCompletedDownloads(forPodcastID: podcastID, modelContext: modelContext)
    }

    func deleteDownloads(forPodcastID podcastID: String, modelContext: ModelContext) {
        do {
            try downloadCleanup.deleteDownloads(forPodcastID: podcastID, modelContext: modelContext)
        } catch {
            lastPlaybackError = "Unable to delete this podcast's downloads: \(error.localizedDescription)"
        }
    }

    func sweepPlayedDownloadsIfEnabled(modelContext: ModelContext) {
        downloadCleanup.sweepPlayedDownloadsIfEnabled(modelContext: modelContext)
    }

    func deletePlayedDownloads(modelContext: ModelContext) {
        downloadCleanup.deletePlayedDownloads(modelContext: modelContext)
    }

    func removablePlayedDownloadCount() -> Int {
        downloadCleanup.removablePlayedDownloadCount()
    }

    func resolvedPlaybackEpisode(
        for snapshot: EpisodeListItemSnapshot,
        source: EpisodePlaybackSource = .stream,
        modelContext: ModelContext
    ) throws -> Episode {
        var episode = library.domainEpisode(for: snapshot)

        switch source {
        case .stream:
            guard episode.audioURL != nil else {
                throw OpenCastCoreError.missingAudioURL
            }
        case .downloaded(let downloadRecord):
            guard downloadRecord.episodeID == snapshot.episodeID,
                  downloadRecord.podcastID == snapshot.podcastID
            else {
                throw EpisodeDownloadError.invalidDownloadedRecord
            }
            guard downloadRecord.state == .completed else {
                throw EpisodeDownloadError.downloadNotComplete
            }
            guard let localFileURL = downloads.localFileURL(for: downloadRecord),
                  downloads.downloadedFileExists(for: downloadRecord)
            else {
                try downloads.markDownloadedFileMissing(downloadRecord, modelContext: modelContext)
                throw EpisodeDownloadError.missingDownloadedFile
            }
            episode.audioURL = localFileURL
            // Wait for the local asset's duration unless its matching
            // transcript already measured it. RSS can exclude inserted ads.
            episode.duration = nil
            if let transcript = transcriptions.record(for: snapshot.episodeID),
               let duration = sanitizedDuration(transcript.audioDuration),
               TranscriptSourceAlignment.downloadMatchesTranscript(
                   trustedDownloadSHA256: downloads.completedSourceIdentity(for: snapshot.episodeID)?.sha256,
                   documentSHA256: transcript.sourceFileSHA256
               ) {
                episode.duration = duration
            }
        }

        return episode
    }

    @discardableResult
    func flushPlaybackProgress(
        modelContext: ModelContext,
        refreshObservableProgress: Bool = true
    ) -> Bool {
        playbackProgressFlushObserver?()
        guard let episode = playback.currentEpisode else {
            return false
        }
        let duration = sanitizedDuration(playback.duration ?? episode.duration)
        let position = sanitizedPosition(playback.position, duration: duration)
        let isUnmoved = playback.state != .playing
            && persistedPlayback?.episodeID == episode.id.rawValue
            && persistedPlayback.map { abs(position - $0.position) < 1.0 } == true
        var didSave = false
        if !isUnmoved {
            listeningHistory.updateSession(
                episodeID: episode.id.rawValue,
                position: position,
                duration: duration,
                modelContext: modelContext
            )
            didSave = library.updateProgress(
                episodeID: episode.id.rawValue,
                podcastID: episode.podcastID.rawValue,
                position: position,
                duration: duration,
                modelContext: modelContext,
                refreshObservableProgress: refreshObservableProgress
            )
            // An unchanged row also reports no save; a failed save leaves its edit pending.
            persistedPlayback = didSave || !modelContext.hasChanges
                ? (episodeID: episode.id.rawValue, position: position)
                : nil
        }
        if LibraryStore.isPlayed(position: position, duration: duration) {
            playbackRestorePreference.clear(modelContext: modelContext)
        } else {
            playbackRestorePreference.remember(
                episode.id.rawValue,
                sourcePlaylistID: currentPlaylistSourceID,
                modelContext: modelContext
            )
        }
        return didSave
    }

    func restorePreviousPlaybackIfAvailable(modelContext: ModelContext) {
        guard playback.currentEpisode == nil else {
            return
        }

        guard let record = restorableEpisode(modelContext: modelContext) else {
            // A library that never loaded can't tell that the episode is gone, so the next
            // launch tries again. Not `library.state`: a refresh can return that to idle.
            if library.hasPublishedLibrary {
                playbackRestorePreference.clear(modelContext: modelContext)
            }
            currentPlaylistSourceID = nil
            return
        }

        let storedSourcePlaylistID = playbackRestorePreference.storedSourcePlaylistID(modelContext: modelContext)
        do {
            let episode = try resolvedPlaybackEpisode(
                for: record,
                source: preferredPlaybackSource(for: record.episodeID),
                modelContext: modelContext
            )
            applyPlaybackSettings(for: episode, modelContext: modelContext)
            let boundaries = playbackEpisodeBoundaries(forPodcastID: record.podcastID)
            let startPosition = boundaries.ordinaryStartPosition(
                library.resumePosition(for: record.episodeID),
                duration: episode.duration
            )
            try playback.load(
                episode,
                startPosition: startPosition,
                boundaries: boundaries
            )
            persistedPlayback = (episodeID: record.episodeID, position: startPosition)
            refreshPlaybackSkipZonesForCurrentEpisode()
            currentPlaylistSourceID = storedSourcePlaylistID
            playbackRestorePreference.remember(
                record.episodeID,
                sourcePlaylistID: storedSourcePlaylistID,
                modelContext: modelContext
            )
        } catch {
            playbackRestorePreference.clear(modelContext: modelContext)
            currentPlaylistSourceID = nil
        }
    }

    func requestNowPlayingPresentation() {
        nowPlayingPresentationRequest += 1
    }

    @discardableResult
    func dismissCurrentPlayback(modelContext: ModelContext) -> Bool {
        let hadCurrentEpisode = playback.currentEpisode != nil
        flushPlaybackProgress(modelContext: modelContext)
        dismissNowPlayingAndDiscardFinishedPlayback()
        unloadPlaybackDeferringBookkeeping(modelContext: modelContext)
        return hadCurrentEpisode
    }

    func requestNowPlayingPresentationAfterPrewarm(for episodeID: EpisodeID) {
        Task { [weak self] in
            // Yield so SwiftUI can mount the hidden Now Playing overlay before presenting it.
            await Task.yield()
            guard self?.playback.currentEpisode?.id == episodeID else {
                return
            }

            self?.requestNowPlayingPresentation()
        }
    }

    func requestOnboardingPresentation() {
        onboardingPresentationRequest += 1
    }

    func requestDataNukeConfirmationPresentation() {
        dataNukeConfirmationPresentationRequest += 1
    }

    func requestAIServicesSettingsPresentation() {
        aiServicesSettingsPresentationRequest += 1
    }

    func refreshAnalysisPolicyIfDue() async {
        await analysisPolicy.refreshIfDue()
    }

    func effectiveAnalysisProvider(for feature: AnalysisFeature) -> AnalysisProvider? {
        analysisProviderSelection.effectiveProvider(
            for: feature,
            presences: analysisKeys.presences,
            snapshot: analysisPolicy.snapshot
        )
    }

    func effectiveAnalysisModel(for feature: AnalysisFeature) -> AnalysisModelEntry? {
        analysisProviderSelection.effectiveModel(
            for: feature,
            presences: analysisKeys.presences,
            snapshot: analysisPolicy.snapshot
        )
    }

    func cancelAnalysisRuns(onProvider provider: AnalysisProvider) {
        if adAnalyses.activeDirectProvider == provider {
            adAnalyses.cancelActiveRun(reason: .keyRemoved)
        }
        transcriptAnalyses.cancelActiveRun(onProvider: provider)
    }

    func presentAnalysisKeyRequired(feature: AnalysisFeature, reason: AnalysisKeyRequiredReason) {
        analysisKeyRequired.present(
            feature: feature,
            trialStatus: reason.trialStatus(lastKnown: analysisTrialStatus.status?.trialStatus ?? analysisKeyNotice.trialStatus)
        )
    }

    /// Never while the AdAnalysisWorker serves runs without a key: the notice
    /// announces the trial, and this build has none.
    func isAnalysisKeyNoticeDue() -> Bool {
        !adAnalyses.isServiceConfigured && analysisKeyNotice.isNoticeDue(
            hasSavedKey: analysisKeys.hasSavedKey,
            reachability: analysisTrialReachability.state
        )
    }

    func isAnalysisKeyNoticeAwaitingReachability() -> Bool {
        analysisKeyNotice.isAwaitingReachability(
            hasSavedKey: analysisKeys.hasSavedKey,
            reachability: analysisTrialReachability.state
        )
    }

    @discardableResult
    func presentImportedSubscriptionsNotification(feedURLStrings: Set<String>) -> ImportedSubscriptionsNotification? {
        guard !feedURLStrings.isEmpty else {
            return nil
        }

        if let existing = importedSubscriptionsNotification {
            let notification = existing.merging(feedURLStrings: feedURLStrings)
            importedSubscriptionsNotification = notification
            return notification
        }
        importedSubscriptionsNotificationID += 1
        let notification = ImportedSubscriptionsNotification(
            id: importedSubscriptionsNotificationID,
            feedURLStrings: feedURLStrings
        )
        importedSubscriptionsNotification = notification
        return notification
    }

    func refreshLibraryIfStale(modelContext: ModelContext) async {
        guard allowsAutomaticFeedRefresh else {
            return
        }

        await library.refreshAllIfStale(modelContext: modelContext)
    }

    func nukeAllData(modelContext: ModelContext) async throws {
        try await dataNuke.run(modelContext: modelContext)
    }

    func clearDataNukeError() {
        dataNuke.clearError()
    }

    /// The analysis-queue cancel must precede the store nuke: the nuke's cancel wakes a drain
    /// suspended on the store's change stream, which would otherwise start a fresh network
    /// analysis mid-nuke.
    private func prepareRuntimeForDataNuke() async {
        autoDownloads.cancelPendingWork()
        transcriptionRequests.resetForDataNuke()
        await notificationSettings.deleteInstallIfRegistered()
        library.prepareForDataNuke()
        await transcriptAnalysisQueue.cancelPending()
    }

    @discardableResult
    func markEpisodePlayed(
        _ episode: EpisodeListItemSnapshot,
        modelContext: ModelContext
    ) -> Bool {
        let progress = library.progressRecord(for: episode.episodeID)
        if progress?.isPlayed != true {
            listeningHistory.recordMarkedPlayed(
                episodeID: episode.episodeID,
                podcastID: episode.podcastID,
                priorPosition: isCurrentEpisode(episode) ? playback.position : progress?.position ?? 0,
                duration: sanitizedDuration(episode.duration),
                hadDownload: downloads.record(for: episode.episodeID)?.state == .completed,
                modelContext: modelContext
            )
        }
        let didSave = library.markEpisodePlayed(episode, modelContext: modelContext)
        _ = upNextQueue.remove(episodeID: episode.episodeID, modelContext: modelContext)
        if isCurrentEpisode(episode) {
            // Mark Played is a playback command too, so unload even when persistence was already
            // complete.
            dismissNowPlayingAndDiscardFinishedPlayback()
            playback.unload()
            playbackRestorePreference.clear(modelContext: modelContext)
            currentPlaylistSourceID = nil
        }
        sweepPlayedDownloadsIfEnabled(modelContext: modelContext)
        return didSave
    }

    @discardableResult
    func clearEpisodeProgress(
        _ episode: EpisodeListItemSnapshot,
        modelContext: ModelContext
    ) -> Bool {
        let didClear = library.clearProgress(for: episode, modelContext: modelContext)
        guard didClear else {
            return false
        }

        if isCurrentEpisode(episode) {
            playback.seek(to: 0)
            playbackRestorePreference.clear(modelContext: modelContext)
        }
        return true
    }

    @discardableResult
    func toggleEpisodePlayed(
        _ episode: EpisodeListItemSnapshot,
        modelContext: ModelContext
    ) -> Bool {
        if library.progressRecord(for: episode.episodeID)?.isPlayed == true {
            clearEpisodeProgress(episode, modelContext: modelContext)
        } else {
            markEpisodePlayed(episode, modelContext: modelContext)
        }
    }

    @discardableResult
    func markAllEpisodesPlayed(
        forPodcastID podcastID: String,
        modelContext: ModelContext
    ) -> Bool {
        let didSave = library.markAllPlayed(forPodcastID: podcastID, modelContext: modelContext)
        _ = upNextQueue.removeAll(forPodcastID: podcastID, modelContext: modelContext)
        if playback.currentEpisode?.podcastID.rawValue == podcastID {
            dismissNowPlayingAndDiscardFinishedPlayback()
            playback.unload()
            playbackRestorePreference.clear(modelContext: modelContext)
            currentPlaylistSourceID = nil
        }
        sweepPlayedDownloadsIfEnabled(modelContext: modelContext)
        return didSave
    }

    /// Reapplies the playback settings to the loaded episode, its show's own
    /// speed included.
    func refreshCurrentPlaybackSettings(modelContext: ModelContext) {
        let podcastID = playback.currentEpisode?.podcastID.rawValue
        playbackSettings.load(
            episodeID: playback.currentEpisode?.id.rawValue,
            podcastID: podcastID,
            rateOverride: podcastID.flatMap(library.podcastPlaybackRateOverride(forPodcastID:)),
            modelContext: modelContext,
            playback: playback
        )
    }

    /// The refetch lays a speed another device saved over the live record the library reads; a
    /// plain reapply would miss it.
    func refreshCurrentPlaybackSettingsFromStore(modelContext: ModelContext) {
        if let feedURL = playback.currentEpisode?.podcastID.rawValue {
            let descriptor = FetchDescriptor<SubscriptionRecord>(
                predicate: #Predicate { record in
                    record.feedURL == feedURL
                }
            )
            // A failed refetch reapplies the speed last read.
            _ = try? modelContext.fetch(descriptor)
        }
        refreshCurrentPlaybackSettings(modelContext: modelContext)
    }

    @discardableResult
    func setAppearanceMode(
        _ mode: AppAppearanceMode,
        modelContext: ModelContext
    ) -> Bool {
        appearanceSettings.setMode(mode, modelContext: modelContext)
    }

    /// Sets the loaded episode's own speed; with nothing loaded, the global
    /// speed. A show's own speed is set from the show's page.
    @discardableResult
    func setPlaybackRate(
        _ rate: Float,
        modelContext: ModelContext
    ) -> Bool {
        guard playback.currentEpisode != nil else {
            return playbackSettings.setPlaybackRate(
                rate,
                modelContext: modelContext,
                playback: playback
            )
        }

        return playbackSettings.setEpisodePlaybackRate(
            rate,
            modelContext: modelContext,
            playback: playback
        )
    }

    /// The global speed from Settings: what episodes without their own speed
    /// play at, when their show has none either.
    @discardableResult
    func setDefaultPlaybackRate(
        _ rate: Float,
        modelContext: ModelContext
    ) -> Bool {
        guard playbackSettings.setGlobalPlaybackRate(rate, modelContext: modelContext) else {
            return false
        }
        refreshCurrentPlaybackSettings(modelContext: modelContext)
        return true
    }

    @discardableResult
    func cyclePlaybackRate(modelContext: ModelContext) -> Bool {
        setPlaybackRate(
            PlaybackRateSteps.next(after: playback.rate),
            modelContext: modelContext
        )
    }

    @discardableResult
    func setVoiceBoostMode(
        _ mode: VoiceBoostMode,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setVoiceBoostMode(
            mode,
            episodeID: playback.currentEpisode?.id.rawValue,
            podcastID: playback.currentEpisode?.podcastID.rawValue,
            modelContext: modelContext,
            playback: playback
        )
    }

    @discardableResult
    func setVoiceBoostEnabled(
        _ isEnabled: Bool,
        forEpisodeID episodeID: String,
        podcastID: String?,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setVoiceBoostEnabled(
            isEnabled,
            forEpisodeID: episodeID,
            podcastID: podcastID,
            modelContext: modelContext,
            playback: playback
        )
    }

    @discardableResult
    func setSkipBackwardOption(
        _ option: PlaybackSkipIntervalOption,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setSkipBackwardOption(
            option,
            modelContext: modelContext,
            playback: playback
        )
    }

    @discardableResult
    func setSkipForwardOption(
        _ option: PlaybackSkipIntervalOption,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setSkipForwardOption(
            option,
            modelContext: modelContext,
            playback: playback
        )
    }

    @discardableResult
    func setSmartSpeedEnabled(
        _ isEnabled: Bool,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setSmartSpeedEnabled(
            isEnabled,
            modelContext: modelContext,
            playback: playback
        )
    }

    /// Smart Speed for the loaded episode only.
    @discardableResult
    func setEpisodeSmartSpeedEnabled(
        _ isEnabled: Bool,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setEpisodeSmartSpeedEnabled(
            isEnabled,
            modelContext: modelContext,
            playback: playback
        )
    }

    @discardableResult
    func setVoiceBoostPerEpisodeDefault(
        _ isEnabled: Bool,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setVoiceBoostPerEpisodeDefault(
            isEnabled,
            modelContext: modelContext,
            playback: playback
        )
    }

    @discardableResult
    func setAutoSkipPromosAndAdsEnabled(
        _ isEnabled: Bool,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setAutoSkipPromosAndAdsEnabled(
            isEnabled,
            modelContext: modelContext,
            playback: playback
        )
    }

    @discardableResult
    func setAutoSkipSound(
        _ sound: SkipSound?,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setAutoSkipSound(
            sound,
            modelContext: modelContext,
            playback: playback
        )
    }

    func loadCustomSkipSound(modelContext: ModelContext) {
        playbackSettings.loadCustomSkipSound(modelContext: modelContext)
    }

    @discardableResult
    func importCustomSkipSound(
        from url: URL,
        modelContext: ModelContext
    ) async throws(CustomSkipSoundImportError) -> Bool {
        try await playbackSettings.importCustomSkipSound(
            from: url,
            modelContext: modelContext,
            playback: playback
        )
    }

    @discardableResult
    func removeCustomSkipSound(modelContext: ModelContext) -> Bool {
        playbackSettings.removeCustomSkipSound(modelContext: modelContext, playback: playback)
    }

    @discardableResult
    func setTapToPlayEnabled(
        _ isEnabled: Bool,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setTapToPlayEnabled(isEnabled, modelContext: modelContext)
    }

    @discardableResult
    func setSleepTimerPreset(
        _ duration: SleepTimerPresetDuration,
        at index: Int,
        modelContext: ModelContext
    ) -> Bool {
        playbackSettings.setSleepTimerPreset(duration, at: index, modelContext: modelContext)
    }

    @discardableResult
    func setPrivateNoteButtonsEnabled(_ isEnabled: Bool, modelContext: ModelContext) -> Bool {
        playbackSettings.setPrivateNoteButtonsEnabled(isEnabled, modelContext: modelContext)
    }
    func runVoiceBoostDeviceProbeIfNeeded(modelContext: ModelContext) async {
        #if DEBUG
        guard runsVoiceBoostDeviceProbe, !hasRunVoiceBoostDeviceProbe else {
            return
        }

        hasRunVoiceBoostDeviceProbe = true
        await runVoiceBoostDeviceProbe(trigger: "launch", modelContext: modelContext)
        #endif
    }

    #if DEBUG
    func runVoiceBoostDeviceProbe(trigger: String, modelContext: ModelContext) async {
        let report = await VoiceBoostDeviceProbe().run(
            trigger: trigger,
            appModel: self,
            modelContext: modelContext
        )
        updateVoiceBoostDeviceProbeSummary(from: report)
    }

    func writeVoiceBoostDeviceProbeWaitingForActiveReportIfNeeded() {
        guard runsVoiceBoostDeviceProbe, !hasRunVoiceBoostDeviceProbe else {
            return
        }

        do {
            let report = try VoiceBoostDeviceProbe().writeWaitingForActiveReport(appModel: self)
            updateVoiceBoostDeviceProbeSummary(from: report)
        } catch {
            lastPlaybackError = "Unable to write Voice Boost device probe report: \(error.localizedDescription)"
            refreshVoiceBoostDeviceProbeReportStatus()
        }
    }

    private func updateVoiceBoostDeviceProbeSummary(from report: VoiceBoostDeviceProbeReport) {
        lastVoiceBoostDeviceProbeResult = "\(report.trigger): \(report.result)"
        lastVoiceBoostDeviceProbeApplicationState = "\(report.startedApplicationState) to \(report.finishedApplicationState)"
        refreshVoiceBoostDeviceProbeReportStatus()
    }

    private func refreshVoiceBoostDeviceProbeReportStatus() {
        lastVoiceBoostDeviceProbeReportStatus = FileManager.default.fileExists(atPath: VoiceBoostDeviceProbe.reportURL.path)
            ? "Report Written"
            : "Report Missing"
    }
    #endif

    private func resetRuntimeStateAfterDataNuke(modelContext: ModelContext) async {
        // The unload must precede this method's first suspension: the row wipe has just run, and a
        // periodic flush during an earlier suspension would re-insert a progress row it deleted.
        dismissNowPlayingAndDiscardFinishedPlayback()
        playback.unload()
        // Also before the first suspension: a custom skip sound import that
        // resumes after the row wipe must find this reset already counted,
        // or it would save its preferences into the wiped store.
        playbackSettings.resetAfterDataNuke()
        coreStoresHydrated = false
        libraryEpisodesLoaded = false
        downloadRecordsLoaded = false
        lastPlaybackError = nil
        lastPlaylistError = nil
        lastUnsubscribeErrorMessage = nil
        playbackRestorePreference.resetAfterDataNuke()
        persistedPlayback = nil
        currentPlaylistSourceID = nil
        library.resetAfterDataNuke()
        // The run journals go before any store reloads: a reload's recovery would otherwise count a
        // deleted run's tokens into the wiped usage.
        analysisRuns.deleteAll()
        await downloads.load(modelContext: modelContext)
        listeningHistory.load(modelContext: modelContext)
        downloadSettings.load(modelContext: modelContext)
        transcriptions.load(modelContext: modelContext)
        adAnalyses.load(modelContext: modelContext)
        transcriptAnalysisQueue.resetAfterDataNuke()
        transcriptAnalyses.load(modelContext: modelContext)
        transcriptIntelligence.load(modelContext: modelContext)
        adFreePass.reset()
        upNextQueue.resetAfterDataNuke()
        playlists.resetAfterDataNuke()
        playlistCountSnapshots.removeAll()
        // The wipe took every playlist with it. A legacy copy that had not
        // finished (a failed read or save leaves the flag unset) must not be
        // retried on the next launch and bring those playlists back.
        pendingLegacyLocalPlaylists = nil
        playlistMigrationDefaults.set(true, forKey: PlaylistLocalStoreMigration.completedDefaultsKey)
        adFreePassBackgroundSession.reset()
        transcriptGenerationBackgroundSession.reset()
        analysisTrialStatus.reset()
        transcriptImprovement.resetForDataNuke()
        transcriptionModels.resetAfterDataNuke()
        transcriptionEngineSettings.load(modelContext: modelContext)
        appearanceSettings.load(modelContext: modelContext)
        appIcon.load()
        podcastEpisodeListSettings.load(modelContext: modelContext)
        libraryDisplaySettings.load(modelContext: modelContext)
        playlistDisplaySettings.load(modelContext: modelContext)
        playlists.sortOrder = playlistDisplaySettings.sortOrder
        // Provider keys are Keychain credentials and survive the wipe; only
        // the device-local choices, usage, the key's tier and the notice
        // flag reset.
        analysisProviderSelection.load(modelContext: modelContext)
        analysisUsage.load(modelContext: modelContext)
        analysisKeyTier.load(modelContext: modelContext)
        analysisKeyNotice.load(modelContext: modelContext)
        recentSearches.load(modelContext: modelContext)
        playbackSettings.load(modelContext: modelContext, playback: playback)
        notificationSettings.resetAfterDataNuke()
        onboardingState.load(modelContext: modelContext)
        libraryEpisodesLoaded = true
        downloadRecordsLoaded = true
        coreStoresHydrated = true
        #if DEBUG
        try? FileManager.default.removeItem(at: VoiceBoostDeviceProbe.reportURL)
        lastVoiceBoostDeviceProbeResult = nil
        lastVoiceBoostDeviceProbeApplicationState = nil
        refreshVoiceBoostDeviceProbeReportStatus()
        #endif
        appAttestSuspension.resume()
    }

    private func startSiriMediaUserContextObservation() {
        let library = library
        let discovery = siriMediaDiscovery
        siriMediaUserContextObservationTask = Task {
            var lastPublishedPodcastIDs: Set<String>?
            for await activePodcastIDs in Observations({ library.activePodcastIDs }) {
                guard !Task.isCancelled else {
                    return
                }
                guard activePodcastIDs != lastPublishedPodcastIDs else {
                    continue
                }

                lastPublishedPodcastIDs = activePodcastIDs
                discovery.publishUserContext(subscriptionCount: activePodcastIDs.count)
            }
        }
    }

    private func play(
        _ snapshot: EpisodeListItemSnapshot,
        source: EpisodePlaybackSource,
        startPosition: TimeInterval? = nil,
        presentsNowPlaying: Bool = true,
        autoplay: Bool = true,
        sourcePlaylistID: String? = nil,
        modelContext: ModelContext
    ) throws {
        let episode = try resolvedPlaybackEpisode(for: snapshot, source: source, modelContext: modelContext)
        let isReloadingCurrentEpisode = playback.currentEpisode?.id.rawValue == snapshot.episodeID
        flushPlaybackProgress(modelContext: modelContext)
        nowPlayingProbeMark("play-validated")
        applyPlaybackSettings(for: episode, modelContext: modelContext)
        let boundaries = playbackEpisodeBoundaries(forPodcastID: snapshot.podcastID)
        let requestedStartPosition = startPosition ?? library.resumePosition(for: snapshot.episodeID)
        let resolvedStartPosition = startPosition != nil
            ? requestedStartPosition
            : boundaries.ordinaryStartPosition(requestedStartPosition, duration: episode.duration)
        try playback.load(
            episode,
            startPosition: resolvedStartPosition,
            boundaries: boundaries
        )
        persistedPlayback = nil
        finishedPlaybackPresentation = nil
        // Assigned only once the load succeeds: the flush above remembered
        // the previous episode's pair, and a failed start keeps it. Reloading
        // the loaded episode (a transcript tap) keeps its playlist; any other
        // start outside a playlist ends that playlist, so nothing follows it.
        if let sourcePlaylistID {
            currentPlaylistSourceID = sourcePlaylistID
            _ = upNextQueue.remove(episodeID: snapshot.episodeID, modelContext: modelContext)
        } else if !isReloadingCurrentEpisode {
            currentPlaylistSourceID = nil
            _ = upNextQueue.clear(modelContext: modelContext)
        }
        downloadCleanup.deferPlayedSweep(modelContext: modelContext)
        refreshPlaybackSkipZonesForCurrentEpisode()
        nowPlayingProbeMark("play-loaded")
        playbackRestorePreference.remember(
            snapshot.episodeID,
            sourcePlaylistID: currentPlaylistSourceID,
            modelContext: modelContext
        )
        if autoplay {
            playback.play()
            nowPlayingProbeMark("play-started")
            siriMediaDiscovery.donatePlaybackIfNeeded(for: snapshot)
            if let currentPlaylistSourceID, let playlist = playlist(currentPlaylistSourceID) {
                siriMediaDiscovery.donatePlaylistPlaybackIfNeeded(playlistID: playlist.playlistID, name: playlist.name)
            }
        }
        if presentsNowPlaying {
            requestNowPlayingPresentationAfterPrewarm(for: episode.id)
        }
        autoDetectAdsOnPlayIfQualified(snapshot, modelContext: modelContext)
    }

    private func autoDetectAdsOnPlayIfQualified(
        _ episode: EpisodeListItemSnapshot,
        modelContext: ModelContext
    ) {
        let isEnabled = library.isAdAutoDetectEnabled(forPodcastID: episode.podcastID)
        let queueStatus = adFreePass.queueStatus(for: episode.episodeID)
        guard isEnabled, AdAutoDetectPlayPolicy.admitsPlay(with: queueStatus) else {
            if isEnabled {
                AutoDetectAdsLog.record("play skipped episodeID=\(episode.episodeID) queueStatus=\(queueStatus)")
            }
            return
        }

        Task { [weak self] in
            await self?.enqueueAutoDetectAdsIfQualified(
                episode,
                trigger: "play",
                modelContext: modelContext
            )
        }
    }

    /// Finds the pauses while the download is fresh, so its first Smart
    /// Speed play starts trimmed instead of swapping in mid-episode.
    private func prepareSmartSpeedPausesIfEnabled(_ record: EpisodeDownloadRecord) {
        guard playbackSettings.isSmartSpeedEnabled,
              let fileURL = downloads.localFileURL(for: record)
        else {
            return
        }

        Task(priority: .utility) {
            await SmartSpeedPausePreparer.shared.preparePauses(for: fileURL)
        }
    }

    /// Finds again the pauses a suspended background decode cut short.
    func retryFailedSmartSpeedPausePreparations() {
        guard playbackSettings.isSmartSpeedEnabled else {
            return
        }

        Task(priority: .utility) {
            await SmartSpeedPausePreparer.shared.retryFailedPreparations()
        }
    }

    /// A finished download of an auto-detect show queues its pass right
    /// away.
    private func autoDetectAdsOnDownloadIfQualified(
        _ record: EpisodeDownloadRecord,
        modelContext: ModelContext
    ) {
        // A pass that completed earlier this session still gets a look: the
        // download may be different audio than that pass transcribed.
        let isOutOfQueue = switch adFreePass.queueStatus(for: record.episodeID) {
        case .notQueued, .completed: true
        case .queued, .running, .failed, .keyRequired: false
        }
        let isEnabled = library.isAdAutoDetectEnabled(forPodcastID: record.podcastID)
        let episode = episodeSnapshot(for: record.episodeID)
        AutoDetectAdsLog.record(
            "download completed episodeID=\(record.episodeID) podcastID=\(record.podcastID) "
                + "autoDetect=\(isEnabled) subscriptionsLoaded=\(!library.subscriptions.isEmpty) "
                + "queueStatus=\(adFreePass.queueStatus(for: record.episodeID)) episodeResolved=\(episode != nil) "
                + "sceneActive=\(isSceneActive)"
        )
        guard isEnabled, isOutOfQueue, let episode else {
            return
        }

        Task { [weak self] in
            // A download can finish before anything has loaded the
            // transcripts and analyses the qualification reads.
            await self?.ensurePlaybackDependenciesLoaded(modelContext: modelContext)
            await self?.enqueueAutoDetectAdsIfQualified(
                episode,
                trigger: "download",
                modelContext: modelContext
            )
        }
    }

    private func enqueueAutoDetectAdsIfQualified(
        _ episode: EpisodeListItemSnapshot,
        trigger: String,
        modelContext: ModelContext
    ) async {
        let hasCurrentCompletedAnalysis = await adFreePass.currentCompletedAnalysisVerdict(
            for: episode.episodeID,
            transcriptions: transcriptions,
            adAnalyses: adAnalyses
        )
        // A detached transcript is not the one the pass will analyse: it
        // transcribes the download again and checks the retained replay
        // failure over that new transcript instead.
        var isReplaySuppressed = false
        if isAdAnalysisAttached(for: episode.episodeID),
           let transcript = try? await transcriptions.loadDocument(for: episode.episodeID) {
            do { isReplaySuppressed = try await adAnalyses.automaticReplayError(for: transcript) != nil }
            catch { isReplaySuppressed = true }
        }
        let policy = AdAutoDetectPlayPolicy(
            isAutoDetectEnabled: library.isAdAutoDetectEnabled(forPodcastID: episode.podcastID),
            hasCurrentCompletedAnalysis: hasCurrentCompletedAnalysis,
            isAnalysisAttached: isAdAnalysisAttached(for: episode.episodeID),
            queueStatus: adFreePass.queueStatus(for: episode.episodeID),
            isReplaySuppressed: isReplaySuppressed
        )
        AutoDetectAdsLog.record(
            "\(trigger) qualification episodeID=\(episode.episodeID) enqueue=\(policy.shouldEnqueue) "
                + "autoDetect=\(policy.isAutoDetectEnabled) currentAnalysis=\(hasCurrentCompletedAnalysis) "
                + "attached=\(policy.isAnalysisAttached) replaySuppressed=\(isReplaySuppressed) "
                + "queueStatus=\(policy.queueStatus) queueState=\(adFreePass.queueState)"
        )
        guard policy.shouldEnqueue else {
            return
        }

        // Auto passes never arm the background session;
        // continuation requires an explicit tap.
        adFreePass.enqueue(
            episode: episode,
            origin: .auto,
            context: adFreePassEnqueueContext,
            modelContext: modelContext,
            podcastLanguageCode: podcastLanguageCode(forPodcastID: episode.podcastID),
            refreshSkipZones: { [weak self] in
                await self?.skipZones.zoneCountAfterPass(for: episode) ?? 0
            }
        )
        // A pass queued while the app is in the background (a push wake's
        // auto-download) is suspended with the app; finish it on power.
        chargingCatchUp.scheduleIfNeeded()
    }

    private func applyPlaybackSettings(for episode: Episode, modelContext: ModelContext) {
        playbackSettings.load(
            episodeID: episode.id.rawValue,
            podcastID: episode.podcastID.rawValue,
            rateOverride: library.podcastPlaybackRateOverride(forPodcastID: episode.podcastID.rawValue),
            modelContext: modelContext,
            playback: playback
        )
    }

    func playbackEpisodeBoundaries(forPodcastID podcastID: String) -> PlaybackEpisodeBoundaries {
        let settings = library.podcastPlaybackSkipSettings(forPodcastID: podcastID)
        return PlaybackEpisodeBoundaries(
            skipIntroSeconds: settings.skipIntroSeconds,
            skipOutroSeconds: settings.skipOutroSeconds
        )
    }


    private var currentPlaybackEpisodeSnapshot: EpisodeListItemSnapshot? {
        guard let episode = playback.currentEpisode else {
            return nil
        }

        if let snapshot = library.episode(with: episode.id.rawValue) {
            return snapshot
        }

        return EpisodeListItemSnapshot(episode: episode)
    }

    private func isCurrentEpisode(_ episode: EpisodeListItemSnapshot) -> Bool {
        playback.currentEpisode?.id.rawValue == episode.episodeID
    }

    private func restorableEpisode(modelContext: ModelContext) -> EpisodeListItemSnapshot? {
        guard let episodeID = playbackRestorePreference.storedEpisodeID(modelContext: modelContext),
              let episode = library.episode(with: episodeID),
              library.canRestorePlayback(for: episode)
        else {
            return nil
        }

        return episode
    }

    /// Apple's directory only: the Podcast Index supplement needed a
    /// self-hosted Worker.
    private static func defaultPodcastDirectoryService(
        httpClient: any OpenCastHTTPClient
    ) -> any PodcastDirectoryService {
        ITunesPodcastDirectoryService(httpClient: httpClient)
    }
}
