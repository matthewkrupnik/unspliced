import Foundation
import OpenCastAnalysis
import OpenCastAnalysisProviders
import OpenCastCore
import OpenCastPlayback
import OSLog
import SwiftData

final class OpenCastAppRuntime {
    static let shared = OpenCastAppRuntime()

    let launchConfiguration: OpenCastLaunchConfiguration
    let modelContainer: ModelContainer
    let appModel: OpenCastAppModel
    let performanceDiagnostics = PerformanceDiagnosticsService()

    private init() {
        SearchColdStartProbe.recordProcessStart()
        do {
            let launchConfiguration = OpenCastLaunchConfiguration.current
            self.launchConfiguration = launchConfiguration
            #if DEBUG || OPENCAST_PERFORMANCE_PROBES
            NowPlayingFramePacingProbe.shared.enableIfRequested()
            #endif
            #if DEBUG
            if CloudKitSchemaInitializer.isRequested {
                CloudKitSchemaInitializer.run()
            }
            #endif
            let stores = Self.resolveModelStores(
                layout: .current(),
                usesInMemoryStore: launchConfiguration.usesInMemoryStore,
                relocate: { ModelStoreRelocation.relocate($0) },
                relocationLog: ModelStoreRelocationLog(),
                defaults: .standard
            )
            modelContainer = try OpenCastModelContainerFactory.make(
                inMemory: launchConfiguration.usesInMemoryStore,
                layout: stores.layout
            )
            // Seeds write through the same cache store the app reads.
            let inMemoryCacheStore = launchConfiguration.usesInMemoryStore
                ? SQLiteLocalLibraryCacheStore.inMemory()
                : nil
            if launchConfiguration.seedsUITestData, let inMemoryCacheStore {
                try OpenCastUITestSeedData.seed(
                    in: modelContainer,
                    cacheStore: inMemoryCacheStore,
                    includesCompletedDownload: launchConfiguration.seedsCompletedDownload,
                    includesFailedDownload: launchConfiguration.seedsFailedDownload,
                    includesEpisodeProgress: launchConfiguration.seedsEpisodeProgress,
                    includesCompletedTranscript: launchConfiguration.seedsCompletedTranscript,
                    includesCompletedAdAnalysis: launchConfiguration.seedsCompletedAdAnalysis,
                    includesAdAnalysisSpanAtStart: launchConfiguration.seedsAdAnalysisSpanAtStart
                )
            }
            #if DEBUG
            if launchConfiguration.seedsAppStoreScreenshotData, let inMemoryCacheStore {
                try AppStoreScreenshotSeedData.seed(
                    in: modelContainer,
                    cacheStore: inMemoryCacheStore
                )
            }
            #endif
            if launchConfiguration.seedsOnboardingCompleted {
                try OpenCastUITestSeedData.seedOnboardingCompleted(in: modelContainer)
            }
            if launchConfiguration.seedsAnalysisKeyNoticeSeen {
                try AnalysisUITestFixtures.seedKeyNoticeSeen(in: modelContainer)
            }
            if launchConfiguration.schedulesNotificationLookFixture {
                UITestNotificationLookFixtureScheduler.schedule()
            }
            if launchConfiguration.schedulesAdFreePassNotificationLookFixture {
                UITestAdFreePassNotificationLookFixtureScheduler.schedule()
            }
            #if DEBUG
            if launchConfiguration.schedulesAppStoreAdFreePassNotification {
                AppStoreScreenshotNotificationFixture.schedule()
            }
            if launchConfiguration.schedulesAppStoreEpisodeNotification {
                AppStoreScreenshotEpisodeNotificationFixture.schedule()
            }
            #endif
            let voiceBoostDiagnostics = launchConfiguration.capturesVoiceBoostDiagnostics
                ? VoiceBoostAudioTapDiagnostics()
                : nil
            let cacheController = OpenCastCacheController()
            let httpClient = URLSessionOpenCastHTTPClient(
                configuration: OpenCastURLSessionFactory.sharedConfiguration(
                    cacheDirectory: cacheController.httpCacheDirectory
                )
            )
            let playback = AVFoundationPlaybackController(
                voiceBoostTapDiagnostics: voiceBoostDiagnostics,
                nowPlayingArtworkLoader: SharedNowPlayingArtworkLoader()
            )
            let localLibraryCacheStore = Self.localLibraryCacheStore(
                launchConfiguration: launchConfiguration,
                inMemoryStore: inMemoryCacheStore
            )
            let library = Self.libraryStore(
                launchConfiguration: launchConfiguration,
                localCacheStore: localLibraryCacheStore
            )
            let onboardingState = OnboardingStateStore()
            let transcriptionModels = launchConfiguration.usesInMemoryStore
                ? TranscriptionModelStore(
                    installer: OpenCastUITestTranscriptionModelInstaller(
                        isInstalled: launchConfiguration.seedsTranscriptionModelInstalled
                    )
                )
                : TranscriptionModelStore()
            let syncStatus = Self.syncStatusStore(launchConfiguration: launchConfiguration)
            let appleSpeechAssets = Self.makeAppleSpeechAssetStore()
            let transcriptions = Self.transcriptionStore(launchConfiguration: launchConfiguration)
            let analysisPolicy = Self.analysisPolicyStore(launchConfiguration: launchConfiguration)
            let trialConnection = Self.analysisTrialConnection(launchConfiguration: launchConfiguration)
            appModel = OpenCastAppModel(
                cacheController: cacheController,
                httpClient: httpClient,
                library: library,
                localLibraryCacheStore: localLibraryCacheStore,
                // UI tests keep the in-process downloader: the background
                // session outlives a test's launch.
                downloads: DownloadStore(downloader: launchConfiguration.usesInMemoryStore
                    ? URLSessionEpisodeAudioDownloader()
                    : BackgroundEpisodeAudioDownloader.shared),
                transcriptionModels: transcriptionModels,
                appleSpeechAssets: appleSpeechAssets,
                transcriptions: transcriptions,
                adAnalyses: Self.adAnalysisStore(launchConfiguration: launchConfiguration),
                transcriptIntelligence: Self.transcriptIntelligenceStore(launchConfiguration: launchConfiguration),
                analysisPolicy: analysisPolicy,
                analysisKeys: Self.analysisKeyStore(launchConfiguration: launchConfiguration),
                analysisKeyNotice: AnalysisKeyNoticeStore(trialStatus: launchConfiguration.uiTestAnalysisTrialStatus),
                analysisKeyRequired: Self.analysisKeyRequiredPresenter(launchConfiguration: launchConfiguration),
                analysisKeyTester: Self.analysisKeyTester(launchConfiguration: launchConfiguration),
                analysisRuns: Self.analysisRunRecordStore(launchConfiguration: launchConfiguration),
                analysisTrialConnection: trialConnection,
                analysisTransportFixture: launchConfiguration.uiTestAnalysisTransport,
                analysisContinuedTaskScheduler: launchConfiguration.uiTestChaptersSummarySession
                    .map(UITestAnalysisContinuedTaskScheduler.init(mode:)),
                analysisTrialStatusDefaults: Self.analysisTrialStatusDefaults(launchConfiguration: launchConfiguration),
                playback: playback,
                onboardingState: onboardingState,
                voiceBoostDiagnostics: voiceBoostDiagnostics,
                exposesVoiceBoostDiagnosticsStatus: launchConfiguration.exposesVoiceBoostDiagnosticsStatus,
                runsVoiceBoostDeviceProbe: launchConfiguration.runsVoiceBoostDeviceProbe,
                podcastDirectoryService: Self.podcastDirectoryService(launchConfiguration: launchConfiguration),
                podcastDirectoryResolver: Self.podcastDirectoryResolver(launchConfiguration: launchConfiguration),
                syncStatus: syncStatus,
                allowsAutomaticFeedRefresh: !launchConfiguration.usesInMemoryStore,
                adFreePassPresentationOverride: launchConfiguration.adFreePassPresentationOverride,
                adFreePassQueueOverride: launchConfiguration.adFreePassQueueOverride,
                uiTestSeededChapters: launchConfiguration.seedsChapters ? OpenCastUITestSeedData.seededChapters : nil,
                resumeWidgetPublisher: launchConfiguration.usesInMemoryStore ? nil : .shared,
                legacyLocalPlaylists: stores.legacyLocalPlaylists
            )
        } catch {
            fatalError("Unable to create OpenCast model container: \(error)")
        }
    }

    /// Everything that must happen before the container opens, in order: the
    /// relocation, one log line per store, then the legacy playlist read at
    /// the local URL the relocation resolved, so the read sees the file the
    /// container will open and never depends on what that open does to the
    /// playlist tables it no longer maps. An in-memory launch does none of it;
    /// its configurations never read the layout.
    static func resolveModelStores(
        layout: ModelStoreLayout,
        usesInMemoryStore: Bool,
        relocate: (ModelStoreLayout) -> (layout: ModelStoreLayout, results: [ModelStoreRelocationResult]),
        relocationLog: ModelStoreRelocationLog,
        defaults: UserDefaults
    ) -> (layout: ModelStoreLayout, legacyLocalPlaylists: LegacyLocalPlaylistSnapshot?) {
        guard !usesInMemoryStore else {
            return (layout, nil)
        }
        let relocation = relocate(layout)
        relocationLog.record(relocation.results)
        return (
            relocation.layout,
            legacyLocalPlaylists(storeURL: relocation.layout.localStoreURL, defaults: defaults)
        )
    }

    /// nil once the copy has completed, or when the read fails: a failure must
    /// never reach the launch's `fatalError`, and the next launch retries. An
    /// empty store yields an empty snapshot so the migration records itself done.
    private static func legacyLocalPlaylists(
        storeURL: URL,
        defaults: UserDefaults
    ) -> LegacyLocalPlaylistSnapshot? {
        guard !defaults.bool(forKey: PlaylistLocalStoreMigration.completedDefaultsKey) else {
            return nil
        }
        do {
            return try LegacyLocalPlaylistReader.read(storeURL: storeURL)
                ?? LegacyLocalPlaylistSnapshot()
        } catch {
            Logger(subsystem: "mk.lan.opencast", category: "PlaylistMigration")
                .error("legacy playlist read failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func transcriptIntelligenceStore(
        launchConfiguration: OpenCastLaunchConfiguration
    ) -> TranscriptIntelligenceStore {
        #if DEBUG
        if let availability = launchConfiguration.uiTestTranscriptIntelligenceAvailability {
            return TranscriptIntelligenceStore(
                client: UITestTranscriptIntelligenceClient(modelAvailability: availability)
            )
        }
        #endif
        return TranscriptIntelligenceStore()
    }

    private static func analysisPolicyStore(
        launchConfiguration: OpenCastLaunchConfiguration
    ) -> AnalysisPolicySnapshotStore {
        guard launchConfiguration.usesInMemoryStore else {
            return .live()
        }
        return .fixed(launchConfiguration.uiTestAnalysisPolicy ?? .baked)
    }

    /// UI tests run on fixtures and never reach the AdAnalysisWorker.
    private static func adAnalysisStore(launchConfiguration: OpenCastLaunchConfiguration) -> EpisodeAdAnalysisStore {
        guard !launchConfiguration.usesInMemoryStore, let configuration = AdAnalysisBackendConfiguration.current else {
            return EpisodeAdAnalysisStore()
        }
        return EpisodeAdAnalysisStore(client: URLSessionEpisodeAdAnalysisClient(configuration: configuration))
    }

    private static func analysisKeyStore(
        launchConfiguration: OpenCastLaunchConfiguration
    ) -> AnalysisProviderKeyStore {
        guard launchConfiguration.usesInMemoryStore else {
            return AnalysisProviderKeyStore(storage: KeychainAnalysisProviderKeyStorage())
        }
        let syncs = !launchConfiguration.seedsAnalysisKeysLocalOnly
        var seeded: [AnalysisProvider: (AnalysisProviderKey, syncs: Bool)] = [:]
        for provider in launchConfiguration.seededAnalysisKeyProviders {
            seeded[provider] = (AnalysisUITestFixtures.key(for: provider), syncs: syncs)
        }
        let fault = launchConfiguration.uiTestAnalysisKeyStorageFailures
            .map(AnalysisUITestFixtures.keyStorageFault(failing:))
        return AnalysisProviderKeyStore(storage: InMemoryAnalysisProviderKeyStorage(seeded: seeded, fault: fault))
    }

    private static func analysisKeyRequiredPresenter(
        launchConfiguration: OpenCastLaunchConfiguration
    ) -> AnalysisKeyRequiredPresenter {
        let presenter = AnalysisKeyRequiredPresenter()
        if let feature = launchConfiguration.uiTestAnalysisKeyRequiredFeature {
            presenter.present(
                feature: feature,
                trialStatus: launchConfiguration.uiTestAnalysisTrialStatus ?? .exhausted
            )
        }
        return presenter
    }

    private static func analysisRunRecordStore(launchConfiguration: OpenCastLaunchConfiguration) -> AnalysisRunRecordStore {
        guard launchConfiguration.usesInMemoryStore else { return AnalysisRunRecordStore() }
        return AnalysisRunRecordStore(
            directory: FileManager.default.temporaryDirectory.appending(path: "AnalysisRuns-\(UUID().uuidString)", directoryHint: .isDirectory)
        )
    }

    private static func analysisTrialStatusDefaults(launchConfiguration: OpenCastLaunchConfiguration) -> UserDefaults {
        guard launchConfiguration.usesInMemoryStore,
              let suite = UserDefaults(suiteName: "opencast.uitest.trial-status.\(UUID().uuidString)")
        else {
            return .standard
        }
        return suite
    }

    private static func analysisTrialConnection(launchConfiguration: OpenCastLaunchConfiguration) -> AnalysisTrialConnection {
        guard launchConfiguration.usesInMemoryStore else { return AnalysisTrialConnection() }
        let trial = (launchConfiguration.uiTestAnalysisPolicy ?? .baked).bundle.trial
        let status: AnalysisTrialProxyStatus = switch launchConfiguration.uiTestAnalysisTrialStatus {
        case .unitsLeft(let units)?:
            AnalysisTrialProxyStatus(mode: .trial, unitsRemaining: max(units, 0), startsAt: trial.startsAt, monthPaused: false)
        case .exhausted?:
            AnalysisTrialProxyStatus(mode: .trial, unitsRemaining: 0, startsAt: trial.startsAt, monthPaused: false)
        case .notStarted?, nil:
            AnalysisTrialProxyStatus(mode: .open, unitsRemaining: trial.lifetimeUnits, startsAt: trial.startsAt, monthPaused: false)
        }
        return AnalysisTrialConnection(fixtureStatus: status, isFixture: true)
    }

    private static func analysisKeyTester(
        launchConfiguration: OpenCastLaunchConfiguration
    ) -> any AnalysisKeyTesting {
        guard launchConfiguration.usesInMemoryStore else {
            return AnalysisProviderKeyTester()
        }
        return FixedAnalysisKeyTester(
            results: launchConfiguration.uiTestAnalysisKeyTestResults ?? [.accepted],
            delay: .milliseconds(launchConfiguration.uiTestAnalysisKeyTestDelayMilliseconds ?? 0),
            gate: launchConfiguration.uiTestAnalysisKeyTestGated ? AnalysisKeyTestReleaseGate() : nil,
            tierAnswer: launchConfiguration.uiTestAnalysisTransport?.tierAnswer ?? .inconclusive
        )
    }

    private static func makeAppleSpeechAssetStore() -> AppleSpeechAssetStore {
        #if DEBUG
        if let forcedProvider = DebugForcedAppleSpeechAssetProvider.requestedProvider {
            return AppleSpeechAssetStore(provider: forcedProvider)
        }
        #endif
        return AppleSpeechAssetStore()
    }

    private static func transcriptionStore(
        launchConfiguration: OpenCastLaunchConfiguration
    ) -> EpisodeTranscriptionStore {
        #if DEBUG
        if launchConfiguration.completesTranscriptRequestsForUITesting {
            return EpisodeTranscriptionStore(
                transcriber: OpenCastUITestCompletingEpisodeTranscriber()
            )
        }
        #endif
        return EpisodeTranscriptionStore()
    }

    private static func localLibraryCacheStore(
        launchConfiguration: OpenCastLaunchConfiguration,
        inMemoryStore: SQLiteLocalLibraryCacheStore?
    ) -> (any LocalLibraryCacheStore)? {
        if let databaseURL = SearchColdStartProbe.dedicatedDatabaseURL {
            return SQLiteLocalLibraryCacheStore(databaseURL: databaseURL)
        }
        guard let inMemoryStore else {
            return nil
        }

        #if DEBUG
        if let delayMilliseconds = launchConfiguration.uiTestLibraryLoadDelayMilliseconds {
            return UITestDelayedLocalLibraryCacheStore(
                base: inMemoryStore,
                loadDelay: .milliseconds(delayMilliseconds)
            )
        }
        #endif
        return inMemoryStore
    }

    private static func libraryStore(
        launchConfiguration: OpenCastLaunchConfiguration,
        localCacheStore: (any LocalLibraryCacheStore)?
    ) -> LibraryStore? {
        guard let localCacheStore else {
            return nil
        }
        let feedService: any FeedService
        if let failureCode = launchConfiguration.uiTestFeedTransportFailure {
            feedService = OpenCastUITestFeedTransportFailureService(code: failureCode)
        } else if launchConfiguration.usesUITestSeedFeedRefreshService {
            feedService = OpenCastUITestSeedFeedRefreshService(
                salvagesFeed: launchConfiguration.salvagesUITestSeedFeedRefresh
            )
        } else {
            return nil
        }
        return LibraryStore(feedService: feedService, localCache: localCacheStore)
    }

    private static func podcastDirectoryService(
        launchConfiguration: OpenCastLaunchConfiguration
    ) -> (any PodcastDirectoryService)? {
        #if DEBUG
        if launchConfiguration.usesUITestDirectoryFixture {
            return OpenCastUITestDirectoryService()
        }
        #endif
        return nil
    }

    private static func podcastDirectoryResolver(
        launchConfiguration: OpenCastLaunchConfiguration
    ) -> DirectoryFeedCandidateResolver? {
        #if DEBUG
        if launchConfiguration.usesUITestDirectoryFixture {
            return DirectoryFeedCandidateResolver(feedService: OpenCastUITestDirectoryFeedService())
        }
        #endif
        return nil
    }

    private static func syncStatusStore(
        launchConfiguration: OpenCastLaunchConfiguration
    ) -> SyncStatusStore {
        #if DEBUG
        if let status = launchConfiguration.uiTestCloudKitAccountStatus {
            return SyncStatusStore(
                accountStatusProvider: OpenCastUITestCloudKitAccountStatusProvider(
                    status: status,
                    delay: .milliseconds(launchConfiguration.uiTestCloudKitAccountStatusDelayMilliseconds ?? 0)
                ),
                accountStatusPatience: launchConfiguration.uiTestCloudKitAccountStatusPatienceMilliseconds
                    .map { .milliseconds($0) } ?? SyncStatusStore.defaultAccountStatusPatience
            )
        }
        #endif
        return SyncStatusStore()
    }
}
