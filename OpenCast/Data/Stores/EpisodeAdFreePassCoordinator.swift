import Foundation
import Observation
import OpenCastTranscription
import SwiftData

@Observable
final class EpisodeAdFreePassCoordinator {
    private enum FailureMessage {
        static let transcriptFailed = "Transcript failed."
        static let transcriptCancelled = "Transcript cancelled."
        static let transcriptUnavailable = "Transcript unavailable."
        static let analysisFailed = "Promo/ad analysis failed."
    }

    private(set) var queueState: AdFreePassQueueState = .idle
    private(set) var activeItem: AdFreePassQueueItem?
    private(set) var currentStage: EpisodeAdFreePassStage?
    private(set) var drainCompletedCount = 0
    private(set) var drainFailedCount = 0
    private(set) var drainOutcomes: [AdFreePassQueueItemOutcome] = []
    private(set) var pendingModelConsentEpisodeID: String?
    private(set) var pendingModelConsentByteCount: Int64?
    private(set) var lastFailureEpisodeID: String?
    private(set) var lastFailureMessage: String?
    private var failureMessagesByEpisodeID: [String: String] = [:]
    private var uiProgressMapper = AdFreePassQueueProgressMapper()

    @ObservationIgnored let cancellationSource: AdFreePassCancellationSource
    @ObservationIgnored private var passTask: Task<Void, Never>?
    /// Bumped by each new drain and by `reset()`, so a cancelled drain resuming after an await
    /// cannot touch its successor's queue state.
    @ObservationIgnored private var drainGeneration = 0
    // Observed, unlike its neighbours, so queue mutations invalidate the views that read it.
    private var entries: [QueueEntry] = []
    @ObservationIgnored private var lastPublishedStage: EpisodeAdFreePassStage?
    @ObservationIgnored private var activeTranscriptionEngine: AdFreePassTranscriptionEngine = .productDefault
    @ObservationIgnored private var activeTranscriptionModelIdentity: EpisodeTranscriptionModelIdentity?
    @ObservationIgnored private var stickyComputeProfile: OpenCastTranscriptionComputeProfile?
    @ObservationIgnored private var pausedForEnvironmentalInterrupt = false
    /// A hold for the lifecycle, not for a compute failure: only this kind resumes without the app
    /// coming back.
    @ObservationIgnored private var pausedForLifecycleHold = false
    /// The active item whose pass stops into a lifecycle hold, however its
    /// transcription then ends.
    @ObservationIgnored private var lifecycleHoldEpisodeID: String?
    /// The transcription this queue started for its active item, as opposed
    /// to one it joined.
    @ObservationIgnored private var ownedTranscription: OwnedTranscription?
    @ObservationIgnored private var lastInterruptedEpisodeID: String?
    /// The running item's analysis store, so a cancel stops its device run.
    @ObservationIgnored private var activeAdAnalyses: EpisodeAdAnalysisStore?
    @ObservationIgnored private let launchPreparationGate: @Sendable () async -> Void
    @ObservationIgnored var onStageChange: (@MainActor (EpisodeAdFreePassStage, AdFreePassQueueContext) -> Void)?
    @ObservationIgnored var onQueueTerminal: (@MainActor (AdFreePassQueueTerminalOutcome) -> Void)?
    /// Never called for an automatic item.
    @ObservationIgnored var onKeyRequired: (@MainActor (AnalysisKeyRequiredReason) -> Void)?
    @ObservationIgnored var isBackgroundProtected: @MainActor () -> Bool = { false }
    @ObservationIgnored var prefersAppleSpeech: @MainActor () -> Bool = { false }
    /// Whether an item nobody tapped may run now; asked before such an item
    /// starts its own transcription, and when its lifecycle hold lands.
    @ObservationIgnored var allowsUnattendedWork: @MainActor () -> Bool = { true }
    /// UI-testing stand-in for the live queue (App Store pipeline shot): the
    /// snapshot and per-episode status come from the override, nothing runs.
    @ObservationIgnored var uiTestQueueOverride: AdFreePassQueueUITestOverride?
    @ObservationIgnored var uiTestEpisodeSnapshotResolver: (@MainActor (String) -> EpisodeListItemSnapshot?)?

    init(
        cancellationSource: AdFreePassCancellationSource = AdFreePassCancellationSource(),
        launchPreparationGate: @escaping @Sendable () async -> Void = {}
    ) {
        self.cancellationSource = cancellationSource
        self.launchPreparationGate = launchPreparationGate
    }

    var activeEpisodeID: String? {
        activeItem?.episodeID
    }

    var queueItems: [AdFreePassQueueItem] {
        entries.map(\.item)
    }

    var isQueuePausedForEnvironmentalInterrupt: Bool {
        queueState == .pausedInterrupted && pausedForEnvironmentalInterrupt
    }

    var isHoldingUnattendedItem: Bool {
        isQueuePausedForEnvironmentalInterrupt && entries.first?.item.origin.isUnattended == true
    }

    var ownsUnattendedActiveTranscription: Bool {
        activeItem?.origin.isUnattended == true && ownsActiveTranscription
    }

    private var ownsActiveTranscription: Bool {
        guard let ownedTranscription else {
            return false
        }
        return ownedTranscription.transcriptions.activeRunID == ownedTranscription.runID
    }

    var queueSnapshot: AdFreePassQueueSnapshot {
        if let uiTestQueueOverride {
            return overriddenQueueSnapshot(uiTestQueueOverride)
        }

        return AdFreePassQueueSnapshot(
            state: queueState,
            activeEpisodeID: activeItem?.episodeID,
            activeEpisodeTitle: activeItem?.episode.title,
            activeArtworkURL: activeItem?.episode.artworkURL,
            currentStage: activeItem != nil ? currentStage : nil,
            finishedItemCount: finishedItemCount,
            totalItemCount: drainTotalItemCount,
            completedCount: drainCompletedCount,
            failedCount: drainFailedCount,
            fractionCompleted: uiProgressMapper.fractionCompleted,
            outcomes: drainOutcomes,
            pendingItems: entries.map(\.item),
            pendingModelConsentByteCount: pendingModelConsentByteCount
        )
    }

    func queueStatus(for episodeID: String) -> AdFreePassQueueEpisodeStatus {
        if let uiTestQueueOverride {
            if uiTestQueueOverride.activeEpisodeID == episodeID {
                return .running
            }
            if let index = uiTestQueueOverride.pendingEpisodeIDs.firstIndex(of: episodeID) {
                return .queued(ahead: index + 1)
            }
            return .notQueued
        }

        if activeItem?.episodeID == episodeID {
            return .running
        }

        if let index = entries.firstIndex(where: { $0.item.episodeID == episodeID }) {
            let ahead = index + (activeItem != nil ? 1 : 0)
            return .queued(ahead: ahead)
        }

        if let outcome = drainOutcomes.last(where: { $0.episodeID == episodeID }) {
            switch outcome.kind {
            case .completed(let zoneCount):
                return .completed(zoneCount: zoneCount)
            case .failed(let message):
                return .failed(message: message)
            case .keyRequired(let reason):
                return .keyRequired(reason)
            }
        }

        return .notQueued
    }

    private func overriddenQueueSnapshot(_ override: AdFreePassQueueUITestOverride) -> AdFreePassQueueSnapshot {
        let activeEpisode = uiTestEpisodeSnapshotResolver?(override.activeEpisodeID)
        let pendingItems = override.pendingEpisodeIDs.enumerated().compactMap { index, episodeID in
            uiTestEpisodeSnapshotResolver?(episodeID).map { episode in
                AdFreePassQueueItem(episode: episode, origin: .manual, enqueuedAt: .now, sequence: index + 1)
            }
        }
        let itemCount = 1 + pendingItems.count
        let activeFraction: Double = switch override.stage {
        case .downloadingEpisode:
            0.1
        case .transcribing(let progress):
            0.2 + 0.6 * (progress.fractionCompleted ?? 0)
        case .analyzing:
            0.9
        default:
            0.5
        }

        return AdFreePassQueueSnapshot(
            state: .running,
            activeEpisodeID: override.activeEpisodeID,
            activeEpisodeTitle: activeEpisode?.title,
            activeArtworkURL: activeEpisode?.artworkURL,
            currentStage: override.stage,
            finishedItemCount: 0,
            totalItemCount: itemCount,
            completedCount: 0,
            failedCount: 0,
            fractionCompleted: activeFraction / Double(itemCount),
            outcomes: [],
            pendingItems: pendingItems,
            pendingModelConsentByteCount: nil
        )
    }

    func presentation(
        for episode: EpisodeListItemSnapshot?,
        downloads: DownloadStore,
        transcriptionModels: TranscriptionModelStore,
        appleSpeechAssets: AppleSpeechAssetStore,
        transcriptions: EpisodeTranscriptionStore,
        adAnalyses: EpisodeAdAnalysisStore,
        currentZoneCount: Int
    ) -> EpisodeAdFreePassPresentation {
        guard let episode else {
            return .unavailable("No episode playing.")
        }

        let episodeID = episode.episodeID

        if pendingModelConsentEpisodeID == episodeID,
           let pendingModelConsentByteCount {
            return .awaitingModelConsent(byteCount: pendingModelConsentByteCount)
        }

        if let queuedPresentation = queuedPresentation(for: episodeID) {
            return queuedPresentation
        }

        // A hold can land before the transcription wrote a record, which
        // would read as never started.
        if pausedForLifecycleHold, isHoldingUnattendedItem, entries.first?.item.episodeID == episodeID {
            return .pausedInBackground
        }

        if activeEpisodeID == nil,
           let lastFailure = failureMessage(for: episodeID) {
            return .failed(lastFailure)
        }

        if let record = downloads.record(for: episodeID) {
            switch record.state {
            case .downloading:
                return .downloadingEpisode
            case .paused:
                return .failed("Download paused.")
            case .failed, .missing:
                return .failed(record.errorMessage ?? EpisodeDownloadError.missingDownloadedFile.localizedDescription)
            case .completed:
                break
            }
        }

        let presentationEngine = activeEpisodeID == episodeID
            ? activeTranscriptionEngine
            : .productDefault
        let requiresWhisperModel = presentationRequiresWhisperModel(
            for: presentationEngine,
            appleSpeechAssets: appleSpeechAssets
        )

        if activeEpisodeID == episodeID,
           case .installing(_, let fractionCompleted) = appleSpeechAssets.state {
            return .installingSpeechAssets(fractionCompleted: fractionCompleted)
        }

        if requiresWhisperModel {
            switch transcriptionModels.state {
            case .checking:
                return .checkingModel
            case .installing(let progress):
                return .installingModel(progress)
            case .deleting:
                return .modelBusy
            case .failed(let message) where activeEpisodeID == episodeID:
                return .failed(message)
            case .unknown, .notInstalled, .installed, .repairAvailable, .failed:
                break
            }
        }

        let downloadRecord = downloads.record(for: episodeID)
        let transcriptRecord: EpisodeTranscriptRecord
        switch transcriptions.jobState(
            for: episodeID,
            downloadRecord: downloadRecord,
            modelState: transcriptionModels.state,
            modelIdentity: activeEpisodeID == episodeID ? activeTranscriptionModelIdentity : nil,
            requiresInstalledWhisperModel: requiresWhisperModel
        ) {
        case .running(let progress):
            return .transcribing(progress)
        case .failed(let record):
            return .failed(record.errorMessage ?? "Transcript failed.")
        case .cancelled:
            return .failed("Transcript cancelled.")
        case .interrupted(let record):
            return transcriptions.isEnvironmentalInterruption(record) ? .pausedInBackground : .interrupted
        case .completed(let record):
            transcriptRecord = record
        case .unavailable, .downloadRequired, .modelRequired, .modelBusy, .ready:
            if let lastFailure = failureMessage(for: episodeID) {
                return .failed(lastFailure)
            }
            return .idle
        }

        if adAnalyses.isRunning(for: episodeID) {
            return .analyzing
        }
        // The pass waits for another episode's run, so this one's record says nothing yet.
        if activeEpisodeID == episodeID, adAnalyses.hasActiveJob, case .analyzing = currentStage {
            return .analyzing
        }

        guard let analysisRecord = adAnalyses.record(for: episodeID) else {
            if let lastFailure = failureMessage(for: episodeID) {
                return .failed(lastFailure)
            }
            if let unavailableMessage = adAnalyses.analysisStartUnavailableMessage {
                return .unavailable(unavailableMessage)
            }
            return .idle
        }

        switch analysisRecord.state {
        case .queued, .running:
            return .analyzing
        case .completed:
            guard let isCurrent = completedAnalysisVerdictIfAvailable(
                for: episodeID,
                transcriptions: transcriptions,
                adAnalyses: adAnalyses
            ) else {
                return .checkingAnalysis
            }
            guard isCurrent else {
                return .outdated
            }
            return isAnalysisAttached(for: episodeID, transcriptions: transcriptions, downloads: downloads)
                ? .completed(zoneCount: currentZoneCount)
                : .detached
        case .failed:
            guard analysisRecord.transcriptState == .completed,
                  analysisRecord.transcriptUpdatedAt.truncatedToWholeSeconds
                    == transcriptRecord.updatedAt.truncatedToWholeSeconds
            else {
                return .outdated
            }
            return .failed(analysisRecord.errorMessage ?? "Promo/ad analysis failed.")
        }
    }

    func enqueue(
        episode: EpisodeListItemSnapshot,
        origin: AdFreePassQueueOrigin,
        downloads: DownloadStore,
        transcriptionModels: TranscriptionModelStore,
        appleSpeechAssets: AppleSpeechAssetStore,
        transcriptions: EpisodeTranscriptionStore,
        adAnalyses: EpisodeAdAnalysisStore,
        modelContext: ModelContext,
        transcriptionEngine: AdFreePassTranscriptionEngine = .productDefault,
        podcastLanguageCode: String? = nil,
        presentsKeyScreen: Bool = true,
        prepareBackgroundSession: @escaping @MainActor () -> Void = {},
        refreshSkipZones: @escaping @MainActor () async -> Int
    ) {
        let episodeID = episode.episodeID
        // `presentsKeyScreen` is false when the app restarts a manual item itself.
        let isListenerStart = origin == .manual && presentsKeyScreen

        guard activeItem?.episodeID != episodeID else {
            if origin == .auto {
                AutoDetectAdsLog.record("enqueue ignored episodeID=\(episodeID) reason=alreadyActive")
            }
            return
        }

        if let index = entries.firstIndex(where: { $0.item.episodeID == episodeID }) {
            if origin == .auto {
                AutoDetectAdsLog.record("enqueue ignored episodeID=\(episodeID) reason=alreadyQueued queueState=\(queueState)")
            }
            if isListenerStart {
                entries[index].presentsKeyScreen = true
            }
            resumePausedQueueIfHeadReEnqueued(
                episodeID: episodeID,
                prepareBackgroundSession: prepareBackgroundSession
            )
            return
        }

        beginDrainSessionIfNeeded()

        let insertsAtFront = origin == .auto
            || (queueState == .pausedInterrupted && lastInterruptedEpisodeID == episodeID)
        let item = AdFreePassQueueItem(
            episode: episode,
            origin: origin,
            enqueuedAt: .now,
            sequence: nextSequence(front: insertsAtFront)
        )
        let dependencies = PassDependencies(
            downloads: downloads,
            transcriptionModels: transcriptionModels,
            appleSpeechAssets: appleSpeechAssets,
            transcriptions: transcriptions,
            adAnalyses: adAnalyses,
            modelContext: modelContext,
            transcriptionEngine: transcriptionEngine,
            podcastLanguageCode: podcastLanguageCode,
            prepareBackgroundSession: prepareBackgroundSession,
            refreshSkipZones: refreshSkipZones
        )
        let launchPreparation = Task { [weak self] in
            await Task.yield()
            guard let self else {
                return LaunchPreparationOutcome.failed
            }
            return await self.prepareAcceptedItemLaunch(
                item: item,
                dependencies: dependencies
            )
        }
        let entry = QueueEntry(
            item: item,
            deps: dependencies,
            launchPreparation: launchPreparation,
            presentsKeyScreen: isListenerStart
        )
        if insertsAtFront {
            entries.insert(entry, at: 0)
        } else {
            entries.append(entry)
        }
        clearFailure(episodeID: episodeID)

        if origin == .auto {
            AutoDetectAdsLog.record("enqueued episodeID=\(episodeID) queueState=\(queueState) pending=\(entries.count)")
        }
        switch queueState {
        case .idle:
            startDrain()
        case .pausedInterrupted where lastInterruptedEpisodeID == episodeID:
            startDrain()
        case .running, .pausedInterrupted, .awaitingModelConsent:
            break
        }
        SoundLabResponsivenessDiagnostics.mark(
            "queue-state-acknowledged",
            episodeID: episodeID
        )
    }

    func restorePersistedQueue(
        resolveEpisode: (String) -> EpisodeListItemSnapshot?,
        downloads: DownloadStore,
        transcriptionModels: TranscriptionModelStore,
        appleSpeechAssets: AppleSpeechAssetStore,
        transcriptions: EpisodeTranscriptionStore,
        adAnalyses: EpisodeAdAnalysisStore,
        modelContext: ModelContext,
        podcastLanguageCode: (String) -> String?,
        refreshSkipZones: @escaping @MainActor (EpisodeListItemSnapshot) async -> Int
    ) {
        let records: [AdFreePassQueueItemRecord]
        do {
            records = try modelContext.fetch(
                FetchDescriptor<AdFreePassQueueItemRecord>(sortBy: [SortDescriptor(\.sequence)])
            )
        } catch {
            AdFreePassBackgroundRunLog.record("queue restore fetch failed error=\(error.localizedDescription)")
            return
        }
        guard !records.isEmpty else {
            return
        }

        var didDropRecords = false
        for record in records {
            let alreadyQueued = entries.contains { $0.item.episodeID == record.episodeID }
                || activeItem?.episodeID == record.episodeID
            if alreadyQueued {
                continue
            }

            guard let origin = AdFreePassQueueOrigin(rawValue: record.originRawValue),
                  let episode = resolveEpisode(record.episodeID)
            else {
                AutoDetectAdsLog.record(
                    "restore dropped episodeID=\(record.episodeID) origin=\(record.originRawValue) reason=unresolved"
                )
                modelContext.delete(record)
                didDropRecords = true
                continue
            }

            let item = AdFreePassQueueItem(
                episode: episode,
                origin: origin,
                enqueuedAt: record.enqueuedAt,
                sequence: record.sequence
            )
            // Restored items drain foreground-opportunistically; background
            // continuation always requires a fresh explicit tap.
            let entry = QueueEntry(
                item: item,
                deps: PassDependencies(
                    downloads: downloads,
                    transcriptionModels: transcriptionModels,
                    appleSpeechAssets: appleSpeechAssets,
                    transcriptions: transcriptions,
                    adAnalyses: adAnalyses,
                    modelContext: modelContext,
                    transcriptionEngine: .productDefault,
                    podcastLanguageCode: podcastLanguageCode(episode.podcastID),
                    prepareBackgroundSession: {},
                    refreshSkipZones: { await refreshSkipZones(episode) }
                ),
                launchPreparation: nil,
                presentsKeyScreen: false
            )
            entries.append(entry)
        }
        if didDropRecords {
            try? modelContext.save()
        }
        AdFreePassBackgroundRunLog.record("queue restored pending=\(entries.count) records=\(records.count)")

        guard !entries.isEmpty, queueState == .idle else {
            return
        }
        beginDrainSessionIfNeeded()
        startDrain()
    }

    /// Stops the active item's own transcription so the item waits at the
    /// head, its record kept, and resumes by itself; whatever the stopped
    /// transcription leaves behind, the pass ends held. Only an unattended
    /// item's transcription this queue started is stopped: a manual item, or
    /// a transcription the pass joined, is left alone.
    func holdActiveItemForLifecycle(modelContext: ModelContext) {
        guard let activeItem,
              activeItem.origin.isUnattended,
              let ownedTranscription,
              ownsActiveTranscription
        else {
            return
        }

        lifecycleHoldEpisodeID = activeItem.episodeID
        AdFreePassBackgroundRunLog.record("queue lifecycle hold episodeID=\(activeItem.episodeID)")
        ownedTranscription.transcriptions.interruptActiveJob(modelContext: modelContext, holdsForAutoResume: true)
    }

    /// A hold after a compute failure waits for the app, so failing background compute cannot loop.
    func resumeLifecycleHoldIfAllowed() {
        guard pausedForLifecycleHold, isHoldingUnattendedItem, allowsUnattendedWork() else {
            return
        }

        AdFreePassBackgroundRunLog.record("queue lifecycle hold resumed episodeID=\(entries.first?.item.episodeID ?? "none")")
        resumeQueueForEnvironmentalAutoResume()
    }

    func resumeQueueForEnvironmentalAutoResume() {
        guard isQueuePausedForEnvironmentalInterrupt else {
            return
        }

        pausedForEnvironmentalInterrupt = false
        markHeadPresentsKeyScreen(false)
        if let prepareBackgroundSession = entries.first?.deps.prepareBackgroundSession {
            scheduleResumeLaunchPreparation(
                prepareBackgroundSession: prepareBackgroundSession
            )
        }
        startDrain()
    }

    private func markHeadPresentsKeyScreen(_ presents: Bool) {
        guard !entries.isEmpty else {
            return
        }
        entries[0].presentsKeyScreen = presents
    }

    /// The listener's Resume (the queue's, the card's or the consent
    /// button): the head is theirs from now on, whoever queued it.
    func resumePausedQueue() {
        switch queueState {
        case .pausedInterrupted, .awaitingModelConsent:
            pausedForEnvironmentalInterrupt = false
            markHeadPresentsKeyScreen(true)
            if let prepareBackgroundSession = entries.first?.deps.prepareBackgroundSession {
                scheduleResumeLaunchPreparation(
                    prepareBackgroundSession: prepareBackgroundSession
                )
            }
            startDrain()
        case .idle, .running:
            break
        }
    }

    func handleForegroundReturn() {
        stickyComputeProfile = nil
    }

    func republishCurrentStage() {
        guard let lastPublishedStage else {
            return
        }
        onStageChange?(lastPublishedStage, currentQueueContext)
    }

    func reset() {
        cancellationSource.cancel(reason: .reset)
        passTask?.cancel()
        passTask = nil
        drainGeneration += 1
        cancellationSource.clearTask()
        for entry in entries {
            entry.launchPreparation?.cancel()
        }
        entries = []
        activeItem = nil
        activeAdAnalyses = nil
        currentStage = nil
        queueState = .idle
        drainCompletedCount = 0
        drainFailedCount = 0
        drainOutcomes = []
        uiProgressMapper.reset()
        pendingModelConsentEpisodeID = nil
        pendingModelConsentByteCount = nil
        lastFailureEpisodeID = nil
        lastFailureMessage = nil
        failureMessagesByEpisodeID = [:]
        lastPublishedStage = nil
        activeTranscriptionEngine = .productDefault
        activeTranscriptionModelIdentity = nil
        stickyComputeProfile = nil
        pausedForEnvironmentalInterrupt = false
        pausedForLifecycleHold = false
        lifecycleHoldEpisodeID = nil
        ownedTranscription = nil
        lastInterruptedEpisodeID = nil
    }

    func cancelActivePass() {
        cancellationSource.cancel(reason: .userRequest)
        cancelActiveAnalysisRun(reason: .listener)
    }

    func cancelActiveAnalysisRun(reason: EpisodeAdAnalysisCancelReason) {
        guard let activeEpisodeID,
              let activeAdAnalyses,
              activeAdAnalyses.isRunning(for: activeEpisodeID)
        else {
            return
        }
        AdFreePassBackgroundRunLog.record("analysis run cancelled episodeID=\(activeEpisodeID) reason=\(reason)")
        activeAdAnalyses.cancelActiveRun(reason: reason)
    }

    func removePendingItem(episodeID: String, modelContext: ModelContext) {
        guard activeItem?.episodeID != episodeID else {
            return
        }

        let countBefore = entries.count
        for entry in entries where entry.item.episodeID == episodeID {
            entry.launchPreparation?.cancel()
            // An expired run may have left it running for the resume this gives up.
            entry.deps.adAnalyses.settleCancelledRecord(episodeID: episodeID, modelContext: modelContext)
        }
        entries.removeAll { $0.item.episodeID == episodeID }
        guard entries.count != countBefore else {
            return
        }

        removePersistedItem(episodeID: episodeID, modelContext: modelContext)
        if pendingModelConsentEpisodeID == episodeID {
            pendingModelConsentEpisodeID = nil
            pendingModelConsentByteCount = nil
        }
        if entries.isEmpty, passTask == nil {
            queueState = .idle
        }
        AdFreePassBackgroundRunLog.record(
            "queue removed pending episodeID=\(episodeID) pending=\(entries.count) state=\(queueState)"
        )
    }

    /// Drops a removed podcast from the queue: its pending items and their
    /// persisted records, its finished rows, and a pass running for it.
    /// `episodeIDs` matches finished rows, which carry no podcast ID.
    func removeItems(forPodcastID podcastID: String, episodeIDs: Set<String>, modelContext: ModelContext) {
        if activeItem?.episode.podcastID == podcastID {
            cancelActivePass()
        }

        for episodeID in entries.filter({ $0.item.episode.podcastID == podcastID }).map(\.item.episodeID) {
            removePendingItem(episodeID: episodeID, modelContext: modelContext)
        }
        // Records a restore never loaded into `entries` would come back on
        // the next launch.
        let descriptor = FetchDescriptor<AdFreePassQueueItemRecord>(
            predicate: #Predicate { $0.podcastID == podcastID }
        )
        if let records = try? modelContext.fetch(descriptor), !records.isEmpty {
            let activeEpisodeID = activeEpisodeID
            for record in records where record.episodeID != activeEpisodeID {
                modelContext.delete(record)
            }
            try? modelContext.save()
        }

        for outcome in drainOutcomes where episodeIDs.contains(outcome.episodeID) {
            adjustDrainCount(for: outcome.kind, by: -1)
            failureMessagesByEpisodeID[outcome.episodeID] = nil
        }
        drainOutcomes.removeAll { episodeIDs.contains($0.episodeID) }
        if let lastFailureEpisodeID, episodeIDs.contains(lastFailureEpisodeID) {
            clearFailure(episodeID: lastFailureEpisodeID)
        }
    }

    // MARK: - Queue drain

    private struct PassDependencies {
        let downloads: DownloadStore
        let transcriptionModels: TranscriptionModelStore
        let appleSpeechAssets: AppleSpeechAssetStore
        let transcriptions: EpisodeTranscriptionStore
        let adAnalyses: EpisodeAdAnalysisStore
        let modelContext: ModelContext
        let transcriptionEngine: AdFreePassTranscriptionEngine
        let podcastLanguageCode: String?
        let prepareBackgroundSession: @MainActor () -> Void
        let refreshSkipZones: @MainActor () async -> Int
    }

    private struct QueueEntry {
        let item: AdFreePassQueueItem
        let deps: PassDependencies
        var launchPreparation: Task<LaunchPreparationOutcome, Never>?
        /// True only for a run the listener asked for: a manual start, a re-tap or Resume.
        var presentsKeyScreen: Bool
    }

    private enum LaunchPreparationOutcome {
        case ready
        case skip
        case failed
    }

    private enum PassOutcome {
        case completed(zoneCount: Int)
        case failed(message: String)
        case awaitingConsent
        case interrupted(environmental: Bool)
        case keyRequired(AnalysisKeyRequiredReason)
        /// An unattended item stopped, or kept from starting, because it may
        /// not run now; it waits at the head and resumes by itself.
        case heldForLifecycle

        /// An end that a stopped transcription leaves: the store's own
        /// interruption, or a start stopped before its record existed.
        var isStoppedTranscription: Bool {
            switch self {
            case .failed, .interrupted:
                true
            case .completed, .awaitingConsent, .keyRequired, .heldForLifecycle:
                false
            }
        }
    }

    private struct OwnedTranscription {
        let transcriptions: EpisodeTranscriptionStore
        let runID: UUID
    }

    private var finishedItemCount: Int {
        drainCompletedCount + drainFailedCount
    }

    private var drainTotalItemCount: Int {
        finishedItemCount + (activeItem != nil ? 1 : 0) + entries.count
    }

    private var currentQueueContext: AdFreePassQueueContext {
        AdFreePassQueueContext(
            finishedItemCount: finishedItemCount,
            totalItemCount: max(drainTotalItemCount, 1),
            episodeTitle: activeItem?.episode.title ?? ""
        )
    }

    private func beginDrainSessionIfNeeded() {
        guard queueState == .idle, entries.isEmpty, activeItem == nil else {
            return
        }

        drainCompletedCount = 0
        drainFailedCount = 0
        drainOutcomes = []
        uiProgressMapper.reset()
        currentStage = nil
        lastInterruptedEpisodeID = nil
        pausedForEnvironmentalInterrupt = false
        pausedForLifecycleHold = false
    }

    private func resumePausedQueueIfHeadReEnqueued(
        episodeID: String,
        prepareBackgroundSession: @escaping @MainActor () -> Void
    ) {
        guard entries.first?.item.episodeID == episodeID else {
            return
        }

        switch queueState {
        case .awaitingModelConsent, .pausedInterrupted:
            pausedForEnvironmentalInterrupt = false
            scheduleResumeLaunchPreparation(
                prepareBackgroundSession: prepareBackgroundSession
            )
            startDrain()
        case .idle, .running:
            break
        }
    }

    private func scheduleResumeLaunchPreparation(
        prepareBackgroundSession: @escaping @MainActor () -> Void
    ) {
        guard !entries.isEmpty else {
            return
        }

        let episodeID = entries[0].item.episodeID
        entries[0].launchPreparation = Task {
            await Task.yield()
            await launchPreparationGate()
            await SoundLabResponsivenessDiagnostics.holdLaunchPreparationIfRequested()
            guard !Task.isCancelled else {
                return LaunchPreparationOutcome.skip
            }
            prepareBackgroundSession()
            SoundLabResponsivenessDiagnostics.mark(
                "background-session-armed",
                episodeID: episodeID
            )
            return LaunchPreparationOutcome.ready
        }
    }

    private func prepareAcceptedItemLaunch(
        item: AdFreePassQueueItem,
        dependencies: PassDependencies
    ) async -> LaunchPreparationOutcome {
        await launchPreparationGate()
        await SoundLabResponsivenessDiagnostics.holdLaunchPreparationIfRequested()
        guard !Task.isCancelled else {
            return .skip
        }

        if item.origin.isUnattended,
           await currentCompletedAnalysisVerdict(
               for: item.episodeID,
               transcriptions: dependencies.transcriptions,
               adAnalyses: dependencies.adAnalyses
           ),
           isAnalysisAttached(
               for: item.episodeID,
               transcriptions: dependencies.transcriptions,
               downloads: dependencies.downloads
           ) {
            AutoDetectAdsLog.record("launch skipped episodeID=\(item.episodeID) reason=currentAnalysis")
            return .skip
        }

        do {
            try persistItem(item, modelContext: dependencies.modelContext)
            SoundLabResponsivenessDiagnostics.mark(
                "queue-record-persisted",
                episodeID: item.episodeID
            )
        } catch {
            recordFailure(error.localizedDescription, episodeID: item.episodeID)
            return .failed
        }

        dependencies.prepareBackgroundSession()
        SoundLabResponsivenessDiagnostics.mark(
            "background-session-armed",
            episodeID: item.episodeID
        )
        AdFreePassBackgroundRunLog.record(
            "queue enqueued episodeID=\(item.episodeID) origin=\(item.origin.rawValue) pending=\(entries.count) state=\(queueState)"
        )
        return .ready
    }

    private func startDrain() {
        guard passTask == nil, !entries.isEmpty else {
            return
        }

        pausedForLifecycleHold = false
        queueState = .running
        drainGeneration += 1
        let generation = drainGeneration
        let task = Task { [weak self] in
            guard let self else {
                return
            }

            await drainQueue(generation: generation)
        }
        passTask = task
        cancellationSource.start(task)
    }

    private func drainQueue(generation: Int) async {
        // Keeps the loaded model across this drain's items, saving a ~4.4 s load each; it must end
        // on every exit path.
        let retentionStore = entries.first?.deps.transcriptions
        retentionStore?.beginModelRetentionDrain()
        var endsRetentionOnExit = true
        defer {
            if endsRetentionOnExit, let retentionStore {
                Task { await retentionStore.endModelRetentionDrain() }
            }
        }

        while !entries.isEmpty {
            let pendingEntry = entries[0]
            let launchPreparation = await pendingEntry.launchPreparation?.value ?? .ready
            // A reset() (and possibly a successor drain) may have run during
            // the await; a drain that lost ownership must not touch queue
            // state on its way out.
            guard generation == drainGeneration else {
                return
            }
            guard !Task.isCancelled else {
                pausedForEnvironmentalInterrupt = cancellationSource.lastCancellationReason != .userRequest
                endDrain(
                    state: entries.isEmpty ? .idle : .pausedInterrupted,
                    terminal: .interrupted
                )
                return
            }
            guard entries.first?.item.episodeID == pendingEntry.item.episodeID else {
                continue
            }
            if launchPreparation == .skip {
                entries.removeFirst()
                continue
            }
            guard launchPreparation == .ready else {
                let failedEntry = entries.removeFirst()
                let message = failureMessage(for: failedEntry.item.episodeID)
                    ?? "Unable to save the ad detection request."
                recordOutcome(AdFreePassQueueItemOutcome(
                    episodeID: failedEntry.item.episodeID,
                    episodeTitle: failedEntry.item.episode.title,
                    artworkURL: failedEntry.item.episode.artworkURL,
                    kind: .failed(message: message)
                ))
                continue
            }

            let entry = entries.removeFirst()
            activeItem = entry.item
            activeAdAnalyses = entry.deps.adAnalyses
            lastPublishedStage = nil
            activeTranscriptionEngine = entry.deps.transcriptionEngine
            activeTranscriptionModelIdentity = nil
            lifecycleHoldEpisodeID = nil
            ownedTranscription = nil
            AdFreePassBackgroundRunLog.record(
                "queue item starting episodeID=\(entry.item.episodeID) origin=\(entry.item.origin.rawValue) finished=\(finishedItemCount) total=\(drainTotalItemCount)"
            )
            AdFreePassBackgroundRunLog.record(
                "transcription engine requested=\(entry.deps.transcriptionEngine.logDescription)"
            )

            var outcome = await runPass(entry)
            if entry.item.origin == .auto {
                AutoDetectAdsLog.record("pass ended episodeID=\(entry.item.episodeID) outcome=\(outcome)")
            }

            guard generation == drainGeneration else {
                return
            }

            // The mark, not the record, decides: a start stopped before its
            // record existed reads as a failed transcription. A cancelled
            // drain (the listener's cancel, a card expiry) is never a hold.
            if lifecycleHoldEpisodeID == entry.item.episodeID,
               outcome.isStoppedTranscription,
               !Task.isCancelled {
                outcome = .heldForLifecycle
            }
            lifecycleHoldEpisodeID = nil
            ownedTranscription = nil

            if isBackgroundProtected(),
               entry.deps.transcriptions.lastEnvironmentalComputeFallbackEpisodeID == entry.item.episodeID {
                stickyComputeProfile = .cpuOnly
            }
            activeItem = nil
            activeAdAnalyses = nil
            activeTranscriptionEngine = .productDefault
            activeTranscriptionModelIdentity = nil

            switch outcome {
            case .completed(let zoneCount):
                recordOutcome(AdFreePassQueueItemOutcome(
                    episodeID: entry.item.episodeID,
                    episodeTitle: entry.item.episode.title,
                    artworkURL: entry.item.episode.artworkURL,
                    kind: .completed(zoneCount: zoneCount)
                ))
                removePersistedItem(episodeID: entry.item.episodeID, modelContext: entry.deps.modelContext)
            case .failed(let message):
                recordOutcome(AdFreePassQueueItemOutcome(
                    episodeID: entry.item.episodeID,
                    episodeTitle: entry.item.episode.title,
                    artworkURL: entry.item.episode.artworkURL,
                    kind: .failed(message: message)
                ))
                removePersistedItem(episodeID: entry.item.episodeID, modelContext: entry.deps.modelContext)
            case .awaitingConsent:
                entries.insert(entry, at: 0)
                endDrain(state: .awaitingModelConsent, terminal: .awaitingConsent)
                return
            case .interrupted(let environmental):
                if environmental {
                    entries.insert(entry, at: 0)
                    pausedForEnvironmentalInterrupt = true
                } else {
                    lastInterruptedEpisodeID = entry.item.episodeID
                    removePersistedItem(episodeID: entry.item.episodeID, modelContext: entry.deps.modelContext)
                }
                endDrain(state: entries.isEmpty ? .idle : .pausedInterrupted, terminal: .interrupted)
                return
            case .heldForLifecycle:
                // A start stopped before its record read as a failure.
                clearFailure(episodeID: entry.item.episodeID)
                setStage(.interrupted)
                entries.insert(entry, at: 0)
                pausedForEnvironmentalInterrupt = true
                pausedForLifecycleHold = true
                AdFreePassBackgroundRunLog.record("queue item held episodeID=\(entry.item.episodeID) hold=lifecycle")
                endDrain(state: .pausedInterrupted, terminal: .interrupted)
                // End this drain's retention before a resume starts the next drain, which opens
                // its own; ended afterwards, it would close the next drain's.
                endsRetentionOnExit = false
                await retentionStore?.endModelRetentionDrain()
                resumeLifecycleHoldIfAllowed()
                return
            case .keyRequired(let reason):
                recordOutcome(AdFreePassQueueItemOutcome(
                    episodeID: entry.item.episodeID,
                    episodeTitle: entry.item.episode.title,
                    artworkURL: entry.item.episode.artworkURL,
                    kind: .keyRequired(reason)
                ))
                removePersistedItem(episodeID: entry.item.episodeID, modelContext: entry.deps.modelContext)
                // A key the listener just removed in AI Services needs no
                // key screen; the queue row says what to do.
                if entry.presentsKeyScreen,
                   !entry.deps.adAnalyses.endedForKeyRemoval(episodeID: entry.item.episodeID) {
                    onKeyRequired?(reason)
                }
            }
        }

        endDrain(
            state: .idle,
            terminal: .drained(completedCount: drainCompletedCount, failedCount: drainFailedCount)
        )
    }

    private func endDrain(state: AdFreePassQueueState, terminal: AdFreePassQueueTerminalOutcome) {
        queueState = state
        passTask = nil
        cancellationSource.clearTask()
        stickyComputeProfile = nil
        AdFreePassBackgroundRunLog.record(
            "queue drain ended state=\(state) terminal=\(terminal) completed=\(drainCompletedCount) failed=\(drainFailedCount) pending=\(entries.count)"
        )
        onQueueTerminal?(terminal)
    }

    private func runPass(_ entry: QueueEntry) async -> PassOutcome {
        let episode = entry.item.episode
        let deps = entry.deps

        let localReservation: EpisodeTranscriptionWorkCoordinator.LocalReservation
        switch deps.transcriptions.reserveLocalWork(
            for: episode.episodeID,
            allowsSameEpisodeAttachment: true
        ) {
        case .success(let value):
            localReservation = value
        case .failure(let conflict):
            return .failed(message: conflict.localizedDescription)
        }
        defer {
            deps.transcriptions.releaseLocalWork(localReservation)
        }

        do {
            try await ensureTrustedDownload(
                for: episode,
                downloads: deps.downloads,
                modelContext: deps.modelContext
            )

            // A completed transcript of this download's bytes counts as done whatever its engine.
            let transcriptDocument: EpisodeTranscriptDocument
            if !deps.transcriptionEngine.isExplicitOverride,
               let reusableDocument = await reusableCompletedTranscriptDocument(
                   for: episode.episodeID,
                   transcriptions: deps.transcriptions,
                   downloads: deps.downloads
               ) {
                AdFreePassBackgroundRunLog.record(
                    "transcript reuse episodeID=\(episode.episodeID) model=\(reusableDocument.modelIdentifier) version=\(reusableDocument.modelVersion)"
                )
                transcriptDocument = reusableDocument
            } else {
                let transcriptionPlan = try await resolvePlanEnsuringResources(
                    for: deps.transcriptionEngine,
                    episodeID: episode.episodeID,
                    podcastLanguageCode: deps.podcastLanguageCode,
                    transcriptionModels: deps.transcriptionModels,
                    appleSpeechAssets: deps.appleSpeechAssets,
                    transcriptions: deps.transcriptions,
                    modelContext: deps.modelContext
                )
                activeTranscriptionModelIdentity = transcriptionPlan.modelIdentity
                transcriptDocument = try await completedTranscript(
                    for: episode,
                    downloads: deps.downloads,
                    transcriptionModels: deps.transcriptionModels,
                    transcriptions: deps.transcriptions,
                    transcriptionPlan: transcriptionPlan,
                    localReservation: localReservation,
                    modelContext: deps.modelContext
                )
            }
            // The transcript is in hand; a hold asked for a moment too late
            // does not turn what follows into one.
            lifecycleHoldEpisodeID = nil
            try await completedAnalysis(
                for: transcriptDocument,
                transcriptions: deps.transcriptions,
                adAnalyses: deps.adAnalyses,
                allowsExplicitRetry: entry.item.origin == .manual,
                modelContext: deps.modelContext
            )
            let zoneCount = await deps.refreshSkipZones()
            clearFailure(episodeID: episode.episodeID)
            setStage(.completed(zoneCount: zoneCount))
            return .completed(zoneCount: zoneCount)
        } catch PassStop.awaitingModelConsent {
            return .awaitingConsent
        } catch PassStop.keyRequired(let reason) {
            return keyRequiredOutcome(reason, episodeID: episode.episodeID)
        } catch PassStop.interrupted {
            setStage(.interrupted)
            return .interrupted(
                environmental: consumeEnvironmentalInterruption(
                    for: episode.episodeID,
                    transcriptions: deps.transcriptions
                )
            )
        } catch is CancellationError {
            setStage(.interrupted)
            return .interrupted(
                environmental: consumeEnvironmentalInterruption(
                    for: episode.episodeID,
                    transcriptions: deps.transcriptions
                )
            )
        } catch {
            recordFailure(error.localizedDescription, episodeID: episode.episodeID)
            setStage(.failed(message: error.localizedDescription))
            return .failed(message: error.localizedDescription)
        }
    }

    // MARK: - Presentation helpers

    private func queuedPresentation(for episodeID: String) -> EpisodeAdFreePassPresentation? {
        guard let index = entries.firstIndex(where: { $0.item.episodeID == episodeID }) else {
            return nil
        }

        switch queueState {
        case .running:
            return .queued(ahead: index + (activeItem != nil ? 1 : 0))
        case .pausedInterrupted, .awaitingModelConsent, .idle:
            // Paused heads fall through to store-derived presentation so
            // interrupted/consent copy and resume actions surface unchanged.
            return index == 0 ? nil : .queued(ahead: index)
        }
    }

    func hasCurrentCompletedAnalysis(
        for episodeID: String,
        transcriptions: EpisodeTranscriptionStore,
        adAnalyses: EpisodeAdAnalysisStore
    ) -> Bool {
        completedAnalysisVerdictIfAvailable(
            for: episodeID,
            transcriptions: transcriptions,
            adAnalyses: adAnalyses
        ) ?? false
    }

    private func completedAnalysisVerdictIfAvailable(
        for episodeID: String,
        transcriptions: EpisodeTranscriptionStore,
        adAnalyses: EpisodeAdAnalysisStore
    ) -> Bool? {
        guard let analysisRecord = adAnalyses.record(for: episodeID),
              analysisRecord.state == .completed,
              let transcriptRecord = transcriptions.record(for: episodeID),
              transcriptRecord.state == .completed
        else {
            return false
        }

        // Computed off the main actor and cached per record revision: fingerprinting here froze
        // scrolling. Until it lands this reads `false`, so a gate that must not run a pass twice
        // uses `currentCompletedAnalysisVerdict`.
        let transcriptStamp = transcriptRecord.updatedAt
        let analysisStamp = analysisRecord.updatedAt
        if let verdict = completedAnalysisVerdictsByEpisodeID[episodeID],
           verdict.transcriptRecordUpdatedAt == transcriptStamp,
           verdict.analysisRecordUpdatedAt == analysisStamp {
            return verdict.isCurrent
        }

        scheduleCompletedAnalysisVerdictCompute(
            episodeID: episodeID,
            transcriptions: transcriptions,
            adAnalyses: adAnalyses
        )
        return nil
    }

    func currentCompletedAnalysisVerdict(
        for episodeID: String,
        transcriptions: EpisodeTranscriptionStore,
        adAnalyses: EpisodeAdAnalysisStore
    ) async -> Bool {
        guard let analysisRecord = adAnalyses.record(for: episodeID),
              analysisRecord.state == .completed,
              let transcriptRecord = transcriptions.record(for: episodeID),
              transcriptRecord.state == .completed
        else {
            return false
        }

        let transcriptStamp = transcriptRecord.updatedAt
        let analysisStamp = analysisRecord.updatedAt
        if let verdict = completedAnalysisVerdictsByEpisodeID[episodeID],
           verdict.transcriptRecordUpdatedAt == transcriptStamp,
           verdict.analysisRecordUpdatedAt == analysisStamp {
            return verdict.isCurrent
        }

        SoundLabResponsivenessDiagnostics.mark(
            "verdict-documents-load-begin",
            episodeID: episodeID
        )
        async let transcriptLoad = try? transcriptions.loadDocument(for: episodeID)
        async let analysisLoad = try? adAnalyses.loadDocument(for: episodeID)
        let (transcriptDocument, analysisDocument) = await (transcriptLoad, analysisLoad)
        SoundLabResponsivenessDiagnostics.mark(
            "verdict-documents-load-end",
            episodeID: episodeID
        )

        var isCurrent = false
        if let transcriptDocument, let analysisDocument {
            isCurrent = await adAnalyses.isCurrentAnalysisDocumentOffCaller(
                analysisDocument,
                for: transcriptDocument
            )
        }
        if transcriptions.record(for: episodeID)?.updatedAt == transcriptStamp,
           adAnalyses.record(for: episodeID)?.updatedAt == analysisStamp {
            completedAnalysisVerdictsByEpisodeID[episodeID] = CompletedAnalysisVerdict(
                transcriptRecordUpdatedAt: transcriptStamp,
                analysisRecordUpdatedAt: analysisStamp,
                isCurrent: isCurrent
            )
        }
        return isCurrent
    }

    private struct CompletedAnalysisVerdict {
        let transcriptRecordUpdatedAt: Date
        let analysisRecordUpdatedAt: Date
        let isCurrent: Bool
    }

    private var completedAnalysisVerdictsByEpisodeID: [String: CompletedAnalysisVerdict] = [:]
    @ObservationIgnored private var completedAnalysisVerdictComputesInFlight: Set<String> = []

    private func scheduleCompletedAnalysisVerdictCompute(
        episodeID: String,
        transcriptions: EpisodeTranscriptionStore,
        adAnalyses: EpisodeAdAnalysisStore
    ) {
        guard !completedAnalysisVerdictComputesInFlight.contains(episodeID) else {
            return
        }
        completedAnalysisVerdictComputesInFlight.insert(episodeID)
        Task { [weak self] in
            guard let self else {
                return
            }
            _ = await self.currentCompletedAnalysisVerdict(
                for: episodeID,
                transcriptions: transcriptions,
                adAnalyses: adAnalyses
            )
            self.completedAnalysisVerdictComputesInFlight.remove(episodeID)
        }
    }

    // MARK: - Persistence

    private var persistedSequenceBounds: (low: Int, high: Int) {
        let sequences = entries.map(\.item.sequence) + (activeItem.map { [$0.sequence] } ?? [])
        return (low: sequences.min() ?? 0, high: sequences.max() ?? 0)
    }

    private func nextSequence(front: Bool) -> Int {
        let bounds = persistedSequenceBounds
        return front ? bounds.low - 1 : bounds.high + 1
    }

    private func persistItem(_ item: AdFreePassQueueItem, modelContext: ModelContext) throws {
        let record = AdFreePassQueueItemRecord(
            episodeID: item.episodeID,
            podcastID: item.episode.podcastID,
            originRawValue: item.origin.rawValue,
            enqueuedAt: item.enqueuedAt,
            sequence: item.sequence
        )
        modelContext.insert(record)
        do {
            try modelContext.save()
        } catch {
            modelContext.delete(record)
            throw error
        }
    }

    private func removePersistedItem(episodeID: String, modelContext: ModelContext) {
        let descriptor = FetchDescriptor<AdFreePassQueueItemRecord>(
            predicate: #Predicate { $0.episodeID == episodeID }
        )
        guard let records = try? modelContext.fetch(descriptor), !records.isEmpty else {
            return
        }

        for record in records {
            modelContext.delete(record)
        }
        try? modelContext.save()
    }

    // MARK: - Pass steps

    /// Reused only while attached to the trusted download, checked again after the load because
    /// the download can change meanwhile.
    private func reusableCompletedTranscriptDocument(
        for episodeID: String,
        transcriptions: EpisodeTranscriptionStore,
        downloads: DownloadStore
    ) async -> EpisodeTranscriptDocument? {
        guard let record = transcriptions.record(for: episodeID),
              record.state == .completed,
              isTranscriptAttached(sourceFileSHA256: record.sourceFileSHA256, episodeID: episodeID, downloads: downloads)
        else {
            return nil
        }
        SoundLabResponsivenessDiagnostics.mark(
            "transcript-document-load-begin",
            episodeID: episodeID
        )
        let document = try? await transcriptions.loadDocument(for: episodeID)
        SoundLabResponsivenessDiagnostics.mark(
            "transcript-document-load-end",
            episodeID: episodeID
        )
        guard let document,
              isTranscriptAttached(sourceFileSHA256: document.sourceFileSHA256, episodeID: episodeID, downloads: downloads)
        else {
            return nil
        }
        return document
    }

    private func isTranscriptAttached(
        sourceFileSHA256: String,
        episodeID: String,
        downloads: DownloadStore
    ) -> Bool {
        let trustedDownloadSHA256 = downloads.completedSourceIdentity(for: episodeID)?.sha256
        let attachment = EpisodeAdAnalysisAttachment.resolve(
            transcriptSourceSHA256: sourceFileSHA256,
            trustedDownloadSHA256: trustedDownloadSHA256
        )
        guard attachment == .attached else {
            AdFreePassBackgroundRunLog.record(
                "transcript detached episodeID=\(episodeID) transcriptSHA=\(sourceFileSHA256) downloadSHA=\(trustedDownloadSHA256 ?? "none")"
            )
            return false
        }
        return true
    }

    /// Decisions after this read the download store afresh: it can change at every suspension.
    private func ensureTrustedDownload(
        for episode: EpisodeListItemSnapshot,
        downloads: DownloadStore,
        modelContext: ModelContext
    ) async throws {
        setStage(.downloadingEpisode)

        do {
            _ = try await TrustedCompletedDownload.ensure(
                for: episode,
                downloads: downloads,
                modelContext: modelContext,
                onWaitStarted: { try Task.checkCancellation() }
            )
        } catch DownloadStore.CompletedDownloadError.fileMissing {
            throw EpisodeDownloadError.missingDownloadedFile
        } catch let DownloadStore.CompletedDownloadError.notCompleted(state, errorMessage) {
            let message = state == .paused
                ? "Download paused."
                : errorMessage ?? EpisodeDownloadError.missingDownloadedFile.localizedDescription
            throw PassFailure(message)
        }
    }

    private func ensureModelReady(_ transcriptionModels: TranscriptionModelStore) async throws {
        var didStartInstall = false

        while true {
            try Task.checkCancellation()

            let modelChangeSequence = transcriptionModels.changeSequence
            switch transcriptionModels.state {
            case .installed:
                return
            case .repairAvailable, .notInstalled, .unknown:
                guard !didStartInstall else {
                    throw PassFailure("The built-in Whisper model is unavailable.")
                }
                didStartInstall = try await installModelIfConsentedOrStop(transcriptionModels)
            case .failed(let message):
                guard !didStartInstall else {
                    throw PassFailure(message)
                }
                didStartInstall = try await installModelIfConsentedOrStop(transcriptionModels)
            case .installing(let progress):
                setStage(.installingModel(progress))
            case .checking, .deleting:
                break
            }

            try await transcriptionModels.waitForChange(after: modelChangeSequence)
        }
    }

    private func resolvePlanEnsuringResources(
        for engine: AdFreePassTranscriptionEngine,
        episodeID: String,
        podcastLanguageCode: String?,
        transcriptionModels: TranscriptionModelStore,
        appleSpeechAssets: AppleSpeechAssetStore,
        transcriptions: EpisodeTranscriptionStore,
        modelContext: ModelContext
    ) async throws -> EpisodeTranscriptionPlan {
        // Follows the global engine preference, like Generate; an interrupted
        // Whisper checkpoint stays on Whisper so its progress is kept.
        let resolver = EpisodeTranscriptionPlanResolver(
            transcriptionModels: transcriptionModels,
            appleSpeechAssets: appleSpeechAssets,
            prefersRevocationDurableEngine: !prefersAppleSpeech()
                || transcriptions.hasResumableWhisperCheckpoint(for: episodeID)
        )

        switch engine {
        case .selectedWhisperModel:
            try await ensureModelReady(transcriptionModels)
        case .productDefault, .appleSpeech:
            break
        }

        let assetStageTask = engine == .productDefault
            ? observeAssetInstallStages(appleSpeechAssets)
            : nil
        defer {
            assetStageTask?.cancel()
        }

        do {
            return try await resolver.resolve(
                requestedEngine: engine,
                podcastLanguageCode: podcastLanguageCode
            )
        } catch EpisodeTranscriptionError.missingSpeechModel where engine == .productDefault {
            // Whisper fallback with no installed model: run the existing
            // consent/install flow, then re-resolve.
            try await ensureModelReady(transcriptionModels)
            return try await resolver.resolve(
                requestedEngine: engine,
                podcastLanguageCode: podcastLanguageCode
            )
        }
    }

    private func observeAssetInstallStages(
        _ appleSpeechAssets: AppleSpeechAssetStore
    ) -> Task<Void, Never> {
        Task { [weak self] in
            while !Task.isCancelled {
                let sequence = appleSpeechAssets.changeSequence
                if case .installing(_, let fractionCompleted) = appleSpeechAssets.state {
                    self?.setStage(.installingSpeechAssets(fractionCompleted: fractionCompleted))
                }
                do {
                    try await appleSpeechAssets.waitForChange(after: sequence)
                } catch {
                    return
                }
            }
        }
    }

    private func completedTranscript(
        for episode: EpisodeListItemSnapshot,
        downloads: DownloadStore,
        transcriptionModels: TranscriptionModelStore,
        transcriptions: EpisodeTranscriptionStore,
        transcriptionPlan: EpisodeTranscriptionPlan,
        localReservation: EpisodeTranscriptionWorkCoordinator.LocalReservation,
        modelContext: ModelContext
    ) async throws -> EpisodeTranscriptDocument {
        var didStartTranscription = false

        while true {
            try Task.checkCancellation()

            let modelChangeSequence = transcriptionModels.changeSequence
            let transcriptionChangeSequence = transcriptions.changeSequence
            // Re-read every turn: the download can be removed or replaced
            // while the pass waits, and only a transcript of the bytes it
            // now holds counts.
            let downloadRecord = downloads.record(for: episode.episodeID)
            let state = transcriptions.jobState(
                for: episode.episodeID,
                downloadRecord: downloadRecord,
                modelState: transcriptionModels.state,
                modelIdentity: transcriptionPlan.isEngineStrict ? transcriptionPlan.modelIdentity : nil,
                requiresInstalledWhisperModel: transcriptionPlan.requiresInstalledWhisperModel,
                sourceMatch: .trusted(sha256: downloads.completedSourceIdentity(for: episode.episodeID)?.sha256)
            )
            switch state {
            case .completed(let record):
                let admittedSourceSHA256 = record.sourceFileSHA256
                SoundLabResponsivenessDiagnostics.mark(
                    "transcript-document-load-begin",
                    episodeID: episode.episodeID
                )
                guard let document = try? await transcriptions.loadDocument(
                    for: episode.episodeID
                ) else {
                    throw EpisodeTranscriptionError.transcriptDocumentMissing
                }
                SoundLabResponsivenessDiagnostics.mark(
                    "transcript-document-load-end",
                    episodeID: episode.episodeID
                )
                if isTranscriptAttached(
                    sourceFileSHA256: document.sourceFileSHA256,
                    episodeID: episode.episodeID,
                    downloads: downloads
                ) {
                    return document
                }
                // Loop only if the download moved during the load; if it held still, the document
                // is not the transcript its record describes.
                guard downloads.completedSourceIdentity(for: episode.episodeID)?.sha256 != admittedSourceSHA256 else {
                    throw EpisodeTranscriptionError.transcriptDocumentMissing
                }
                continue
            case .running(let progress):
                setStage(.transcribing(progress))
                break
            case .interrupted:
                try await startTranscriptionOrThrowOnSecondAttempt(
                    secondPassError: PassStop.interrupted,
                    didStartTranscription: &didStartTranscription,
                    episode: episode,
                    downloadRecord: downloadRecord,
                    downloads: downloads,
                    transcriptionModels: transcriptionModels,
                    transcriptions: transcriptions,
                    transcriptionPlan: transcriptionPlan,
                    localReservation: localReservation,
                    modelContext: modelContext
                )
            case .ready, .failed, .cancelled:
                try await startTranscriptionOrThrowOnSecondAttempt(
                    secondPassError: secondAttemptError(
                        for: state,
                        episodeID: episode.episodeID,
                        transcriptions: transcriptions
                    ),
                    didStartTranscription: &didStartTranscription,
                    episode: episode,
                    downloadRecord: downloadRecord,
                    downloads: downloads,
                    transcriptionModels: transcriptionModels,
                    transcriptions: transcriptions,
                    transcriptionPlan: transcriptionPlan,
                    localReservation: localReservation,
                    modelContext: modelContext
                )
            case .downloadRequired:
                throw EpisodeTranscriptionError.downloadNotComplete
            case .modelRequired:
                throw EpisodeTranscriptionError.missingSpeechModel
            case .modelBusy:
                try await transcriptionModels.waitForChange(after: modelChangeSequence)
                continue
            case .unavailable:
                throw PassFailure(FailureMessage.transcriptUnavailable)
            }

            try await transcriptions.waitForChange(after: transcriptionChangeSequence)
        }
    }

    private func completedAnalysis(
        for transcriptDocument: EpisodeTranscriptDocument,
        transcriptions: EpisodeTranscriptionStore,
        adAnalyses: EpisodeAdAnalysisStore,
        allowsExplicitRetry: Bool,
        modelContext: ModelContext
    ) async throws {
        if !allowsExplicitRetry, let blocked = try await adAnalyses.automaticReplayError(for: transcriptDocument) { throw blocked }
        let episodeID = transcriptDocument.episodeID
        let progressUpdates = followAnalysisProgress(for: episodeID, adAnalyses: adAnalyses)
        defer {
            progressUpdates.cancel()
        }
        var didStartAnalysis = false

        do {
            while true {
                try Task.checkCancellation()

                let analysisChangeSequence = adAnalyses.changeSequence
                if adAnalyses.isRunning(for: episodeID) {
                    publishAnalyzing(steps: analysisSteps(for: episodeID, adAnalyses: adAnalyses))
                } else if let record = adAnalyses.record(for: episodeID) {
                    switch record.state {
                    case .queued, .running:
                        // No run holds it: an expired run leaves its record
                        // running until a start (or the next launch) moves
                        // it on.
                        try startAnalysisOrThrowOnSecondAttempt(
                            didStartAnalysis: &didStartAnalysis,
                            transcriptDocument: transcriptDocument,
                            transcriptions: transcriptions,
                            adAnalyses: adAnalyses,
                            allowsExplicitRetry: allowsExplicitRetry,
                            modelContext: modelContext
                        )
                    case .completed:
                        if await adAnalyses.hasCurrentCompletedAnalysis(
                            for: transcriptDocument
                        ) {
                            return
                        }
                        try startAnalysisOrThrowOnSecondAttempt(
                            didStartAnalysis: &didStartAnalysis,
                            transcriptDocument: transcriptDocument,
                            transcriptions: transcriptions,
                            adAnalyses: adAnalyses,
                            allowsExplicitRetry: allowsExplicitRetry,
                            modelContext: modelContext
                        )
                    case .failed:
                        guard !didStartAnalysis else {
                            if let reason = record.failureKind?.keyRequiredReason {
                                throw PassStop.keyRequired(reason)
                            }
                            throw analysisPassFailure(
                                episodeID: episodeID,
                                adAnalyses: adAnalyses,
                                recorded: record.errorMessage ?? adAnalyses.lastErrorMessage(for: episodeID)
                            )
                        }
                        try startAnalysisOrThrowOnSecondAttempt(
                            didStartAnalysis: &didStartAnalysis,
                            transcriptDocument: transcriptDocument,
                            transcriptions: transcriptions,
                            adAnalyses: adAnalyses,
                            allowsExplicitRetry: allowsExplicitRetry,
                            modelContext: modelContext
                        )
                    }
                } else {
                    if let unavailableMessage = adAnalyses.analysisStartUnavailableMessage {
                        throw PassFailure(unavailableMessage)
                    }
                    guard !didStartAnalysis else {
                        throw analysisPassFailure(
                            episodeID: episodeID,
                            adAnalyses: adAnalyses,
                            recorded: adAnalyses.lastErrorMessage(for: episodeID)
                        )
                    }
                    try startAnalysisOrThrowOnSecondAttempt(
                        didStartAnalysis: &didStartAnalysis,
                        transcriptDocument: transcriptDocument,
                        transcriptions: transcriptions,
                        adAnalyses: adAnalyses,
                        allowsExplicitRetry: allowsExplicitRetry,
                        modelContext: modelContext
                    )
                }

                try await adAnalyses.waitForChange(after: analysisChangeSequence)
            }
        } catch let error as CancellationError {
            // The store owns the run, so stop its sends here; an expired card keeps it resumable.
            cancelActiveAnalysisRun(
                reason: cancellationSource.lastCancellationReason == .sessionExpiration ? .expiration : .listener
            )
            throw error
        }
    }

    /// The drain shows the key screen itself, so every start here is automatic for the store.
    private func startAnalysisOrThrowOnSecondAttempt(
        didStartAnalysis: inout Bool,
        transcriptDocument: EpisodeTranscriptDocument,
        transcriptions: EpisodeTranscriptionStore,
        adAnalyses: EpisodeAdAnalysisStore,
        allowsExplicitRetry: Bool,
        modelContext: ModelContext
    ) throws {
        let episodeID = transcriptDocument.episodeID
        guard !didStartAnalysis else {
            if let reason = adAnalyses.record(for: episodeID)?.failureKind?.keyRequiredReason {
                throw PassStop.keyRequired(reason)
            }
            throw analysisPassFailure(
                episodeID: episodeID,
                adAnalyses: adAnalyses,
                recorded: adAnalyses.lastErrorMessage(for: episodeID)
            )
        }

        // The store runs one analysis at a time and one started outside the queue holds it. The
        // caller waits for its end, then comes back here.
        guard !adAnalyses.hasActiveJob else {
            publishAnalyzing(steps: nil)
            return
        }

        adAnalyses.startAnalysis(
            transcript: transcriptDocument,
            transcriptState: transcriptions.record(for: episodeID)?.state,
            retryFailed: allowsExplicitRetry,
            presentsKeyScreen: false,
            modelContext: modelContext
        )
        didStartAnalysis = true
        publishAnalyzing(steps: analysisSteps(for: episodeID, adAnalyses: adAnalyses))
    }

    private func analysisPassFailure(
        episodeID: String,
        adAnalyses: EpisodeAdAnalysisStore,
        recorded: String?
    ) -> PassFailure {
        if let kind = adAnalyses.record(for: episodeID)?.failureKind, kind.passUsesCardCopy {
            return PassFailure(EpisodePipelineState.analysisFailedMessage(for: kind))
        }
        return PassFailure(recorded ?? FailureMessage.analysisFailed)
    }

    private func analysisSteps(
        for episodeID: String,
        adAnalyses: EpisodeAdAnalysisStore
    ) -> EpisodeAdFreePassAnalysisSteps? {
        adAnalyses.analysisProgress(for: episodeID).map(EpisodeAdFreePassAnalysisSteps.init)
    }

    /// Nil steps keep the steps already shown.
    private func publishAnalyzing(steps: EpisodeAdFreePassAnalysisSteps?) {
        if steps == nil, case .analyzing(.some) = lastPublishedStage {
            return
        }
        setStage(.analyzing(steps: steps))
    }

    private func followAnalysisProgress(
        for episodeID: String,
        adAnalyses: EpisodeAdAnalysisStore
    ) -> Task<Void, Never> {
        Task { [weak self] in
            for await steps in Observations({
                adAnalyses.analysisProgress(for: episodeID).map(EpisodeAdFreePassAnalysisSteps.init)
            }) {
                guard !Task.isCancelled, let self else {
                    return
                }
                guard case .analyzing = lastPublishedStage else {
                    continue
                }
                publishAnalyzing(steps: steps)
            }
        }
    }

    private func keyRequiredOutcome(_ reason: AnalysisKeyRequiredReason, episodeID: String) -> PassOutcome {
        let message = EpisodePipelineState.analysisFailedMessage(for: EpisodeAnalysisFailureKind(keyRequired: reason))
        recordFailure(message, episodeID: episodeID)
        setStage(.failed(message: message))
        return .keyRequired(reason)
    }

    /// The pass's Whisper model ships with the app, so there is nothing to
    /// download or consent to: this reads the bundled copy again.
    private func installModelIfConsentedOrStop(
        _ transcriptionModels: TranscriptionModelStore
    ) async throws -> Bool {
        pendingModelConsentEpisodeID = nil
        pendingModelConsentByteCount = nil
        transcriptionModels.installPinnedModel()
        return true
    }

    private func startTranscriptionOrThrowOnSecondAttempt(
        secondPassError: @autoclosure () -> any Error,
        didStartTranscription: inout Bool,
        episode: EpisodeListItemSnapshot,
        downloadRecord: EpisodeDownloadRecord?,
        downloads: DownloadStore,
        transcriptionModels: TranscriptionModelStore,
        transcriptions: EpisodeTranscriptionStore,
        transcriptionPlan: EpisodeTranscriptionPlan,
        localReservation: EpisodeTranscriptionWorkCoordinator.LocalReservation,
        modelContext: ModelContext
    ) async throws {
        guard !didStartTranscription else {
            throw secondPassError()
        }
        // A drain that lost its reason to run while it downloaded or
        // analysed must not start transcribing with nobody there.
        if activeItem?.origin.isUnattended == true, !allowsUnattendedWork() {
            lifecycleHoldEpisodeID = episode.episodeID
            AdFreePassBackgroundRunLog.record("queue admission refused episodeID=\(episode.episodeID)")
            throw PassStop.interrupted
        }

        try await startTranscription(
            episode,
            downloadRecord: downloadRecord,
            downloads: downloads,
            transcriptionModels: transcriptionModels,
            transcriptions: transcriptions,
            transcriptionPlan: transcriptionPlan,
            localReservation: localReservation,
            modelContext: modelContext
        )
        didStartTranscription = true
    }

    private func startTranscription(
        _ episode: EpisodeListItemSnapshot,
        downloadRecord: EpisodeDownloadRecord?,
        downloads: DownloadStore,
        transcriptionModels: TranscriptionModelStore,
        transcriptions: EpisodeTranscriptionStore,
        transcriptionPlan: EpisodeTranscriptionPlan,
        localReservation: EpisodeTranscriptionWorkCoordinator.LocalReservation,
        modelContext: ModelContext
    ) async throws {
        guard let downloadRecord else {
            throw EpisodeTranscriptionError.missingDownloadedFile
        }
        guard let localFileURL = downloads.localFileURL(for: downloadRecord),
              downloads.downloadedFileExists(for: downloadRecord)
        else {
            try? downloads.markDownloadedFileMissing(downloadRecord, modelContext: modelContext)
            throw EpisodeTranscriptionError.missingDownloadedFile
        }

        // After a cpuOnly fallback in a protected drain, later Whisper items start on CPU only.
        let initialComputeProfile: OpenCastTranscriptionComputeProfile =
            transcriptionPlan.runEngine == .whisper
                ? (stickyComputeProfile ?? .backgroundSafe)
                : .backgroundSafe

        // A replacement keeps the prior transcript until it completes; an interrupted one also
        // keeps its partial to resume from.
        let replacesCompletedTranscript = transcriptions.record(for: episode.episodeID)?.state == .completed
        let didStart = transcriptions.startTranscription(
            episode,
            downloadRecord: downloadRecord,
            localFileURL: localFileURL,
            engine: transcriptionPlan.runEngine,
            modelIdentity: transcriptionPlan.modelIdentity,
            languageCode: transcriptionPlan.languageCode,
            runLanguageCode: transcriptionPlan.runLanguageCode,
            initialComputeProfile: initialComputeProfile,
            priorCompletedTranscript: replacesCompletedTranscript ? .preserveKeepingInterruptedPartial : .discard,
            priority: Self.transcriptionPriority(for: activeItem?.origin),
            localReservation: localReservation,
            modelContext: modelContext
        )
        if didStart, let runID = transcriptions.activeRunID {
            ownedTranscription = OwnedTranscription(transcriptions: transcriptions, runID: runID)
        }
    }

    /// `.utility` is the priority measured stall-free beside playback.
    private static func transcriptionPriority(for origin: AdFreePassQueueOrigin?) -> TaskPriority? {
        origin?.isUnattended == true ? .utility : nil
    }

    /// A stopped replacement restored the prior transcript, which reads `.ready`, so the store's
    /// note says why. Build it only when it is thrown: reading the cancel note consumes it.
    private func secondAttemptError(
        for state: EpisodeTranscriptionJobState,
        episodeID: String,
        transcriptions: EpisodeTranscriptionStore
    ) -> any Error {
        guard case .ready = state else {
            return PassFailure(transcriptionFailureMessage(state))
        }
        if transcriptions.interruptedReplacement(for: episodeID) != nil {
            return PassStop.interrupted
        }
        if transcriptions.consumeCancelledReplacement(for: episodeID) {
            return PassFailure(FailureMessage.transcriptCancelled)
        }
        return PassFailure(transcriptions.lastErrorMessage(for: episodeID) ?? FailureMessage.transcriptFailed)
    }

    /// Whether the stopped pass should hold its item for the environmental
    /// auto-resume: every stop the listener did not ask for — an
    /// environmental failure, a lifecycle exit, an expired card — keeps it
    /// queued, as the paused notification promises. Only the listener's
    /// cancel drops it. The store's replacement note is still read once.
    private func consumeEnvironmentalInterruption(
        for episodeID: String,
        transcriptions: EpisodeTranscriptionStore
    ) -> Bool {
        _ = transcriptions.consumeInterruptedReplacement(for: episodeID)
        return cancellationSource.lastCancellationReason != .userRequest
    }

    /// The trusted form of attachment, through the pass's own stores.
    func isAnalysisAttached(
        for episodeID: String,
        transcriptions: EpisodeTranscriptionStore,
        downloads: DownloadStore
    ) -> Bool {
        EpisodeAdAnalysisAttachment.resolve(
            transcriptSourceSHA256: transcriptions.record(for: episodeID)?.sourceFileSHA256 ?? "",
            trustedDownloadSHA256: downloads.completedSourceIdentity(for: episodeID)?.sha256
        ) == .attached
    }

    private func presentationRequiresWhisperModel(
        for engine: AdFreePassTranscriptionEngine,
        appleSpeechAssets: AppleSpeechAssetStore
    ) -> Bool {
        switch engine {
        case .productDefault:
            !prefersAppleSpeech() || !appleSpeechAssets.isTranscriberAvailable
        case .selectedWhisperModel:
            true
        case .appleSpeech:
            false
        }
    }

    private func transcriptionFailureMessage(_ state: EpisodeTranscriptionJobState) -> String {
        switch state {
        case .failed(let record):
            record.errorMessage ?? FailureMessage.transcriptFailed
        case .cancelled:
            FailureMessage.transcriptCancelled
        default:
            FailureMessage.transcriptFailed
        }
    }

    /// One row per episode: a retry's result replaces the earlier one,
    /// so a success clears the failure it retried.
    private func recordOutcome(_ outcome: AdFreePassQueueItemOutcome) {
        if let index = drainOutcomes.firstIndex(where: { $0.episodeID == outcome.episodeID }) {
            adjustDrainCount(for: drainOutcomes.remove(at: index).kind, by: -1)
        }
        drainOutcomes.append(outcome)
        adjustDrainCount(for: outcome.kind, by: 1)
    }

    private func adjustDrainCount(for kind: AdFreePassQueueItemOutcome.Kind, by delta: Int) {
        switch kind {
        case .completed:
            drainCompletedCount += delta
        case .failed, .keyRequired:
            drainFailedCount += delta
        }
    }

    private func failureMessage(for episodeID: String) -> String? {
        failureMessagesByEpisodeID[episodeID]
    }

    private func recordFailure(_ message: String, episodeID: String) {
        failureMessagesByEpisodeID[episodeID] = message
        lastFailureEpisodeID = episodeID
        lastFailureMessage = message
    }

    private func clearFailure(episodeID: String) {
        failureMessagesByEpisodeID[episodeID] = nil
        if lastFailureEpisodeID == episodeID {
            lastFailureEpisodeID = nil
            lastFailureMessage = nil
        }
    }

    private func setStage(_ stage: EpisodeAdFreePassStage) {
        guard lastPublishedStage != stage else {
            return
        }

        let isFirstConcreteStage = lastPublishedStage == nil
        lastPublishedStage = stage
        currentStage = stage
        if isFirstConcreteStage {
            SoundLabResponsivenessDiagnostics.mark(
                "coordinator-first-concrete-stage",
                episodeID: activeEpisodeID
            )
        }
        let context = currentQueueContext
        _ = uiProgressMapper.update(for: stage, queueContext: context)
        onStageChange?(stage, context)
    }

    private enum PassStop: Error {
        case awaitingModelConsent
        case interrupted
        case keyRequired(AnalysisKeyRequiredReason)
    }

    private struct PassFailure: LocalizedError {
        var message: String

        init(_ message: String) {
            self.message = message
        }

        var errorDescription: String? {
            message
        }
    }

}
