import UIKit
import XCTest

final class OpenCastUITests: XCTestCase {
    // Keep these in sync with OpenCastUITestSeedData episode/feed IDs and the row identifier helpers.
    private static let seededEpisodeRowIdentifier = "episode-row-ui-test-episode-1"
    private static let seededDownloadSelectionRowIdentifier = "download-selection-row-ui-test-episode-1"
    private static let seededCompletedEpisodeRowIdentifier = "episode-row-ui-test-episode-completed"
    private static let liveAdAnalysisEpisodeRowIdentifier = "episode-row-audio-illusion-that-proves-we-dont-experience-reality"
    private static let seededFeedURL = "https://example.com/ui-test-feed.xml"
    private static let seededSubscriptionRowIdentifier = "subscription-row-https://example.com/ui-test-feed.xml"
    private static let aardvarkSubscriptionRowIdentifier = "subscription-row-https://example.com/ui-test-aardvark.xml"
    private static let zephyrSubscriptionRowIdentifier = "subscription-row-https://example.com/ui-test-zephyr.xml"
    private static let firstExtraSubscriptionRowIdentifier = "subscription-row-https://example.com/ui-test-extra-1.xml"
    private static let commutePlaylistID = "ui-test-playlist-commute"
    private static let smartPlaylistID = "ui-test-playlist-smart-unplayed"
    private static let playedPlaylistEpisodeID = "ui-test-playlist-episode-2"
    private static let seededQueuedEpisodeIDs = (1...3).map { "ui-test-queued-episode-\($0)" }
    /// The Playlist Settings rows of a smart playlist on the default rule.
    private static let defaultSmartRuleSettings = [
        (clause: "Status", value: "Unplayed"),
        (clause: "Shows", value: "All Shows"),
        (clause: "Sort", value: "Oldest First"),
        (clause: "Length", value: "Any Length"),
        (clause: "Age", value: "Any Time"),
        (clause: "Limit", value: "25 episodes")
    ]
    private static let nowPlayingSourceIdentifier = "Now Playing Source"
    /// The system sheet grabber's accessibility value at the large detent.
    private static let largeDetentGrabberValue = "Expanded"
    private static let seedVoiceBoostModeEnvironmentKey = "OPENCAST_SEED_VOICE_BOOST_MODE"
    private static let seedAdDetectionModeEnvironmentKey = "OPENCAST_SEED_AD_DETECTION_MODE"
    private static let cloudAdDetectionModeValue = "cloud"
    private static let onDeviceAdDetectionModeValue = "onDevice"
    private static let analysisTransportHoldArgument = "--opencast-ui-test-analysis-transport-hold"
    private static let keyRequiredQueueNotice = "Add a key in Settings › AI Services to keep detecting ads"
    private static let liveAdAnalysisTranscriptPathEnvironmentKey = "OPENCAST_SEED_LIVE_AD_ANALYSIS_TRANSCRIPT_PATH"
    private static let liveAdAnalysisResponsePathEnvironmentKey = "OPENCAST_SEED_LIVE_AD_ANALYSIS_RESPONSE_PATH"
    private static let adFreePassPresentationOverrideEnvironmentKey = "OPENCAST_UI_TEST_AD_FREE_PASS_STAGE"
    private static let seedAdAnalysisSpanAtStartEnvironmentKey = "OPENCAST_SEED_AD_ANALYSIS_SPAN_AT_START"
    private static let seedDetachedAdAnalysisEnvironmentKey = "OPENCAST_SEED_DETACHED_AD_ANALYSIS"
    private static let detachedAdAnalysisCaption = "Ad skips unavailable for this audio. Detect Ads Again to restore them."
    private static let scannedEpisodesRemovalSentence =
        "Removing a scanned episode’s audio turns off its automatic ad skips until it is scanned again."
    private static let soundLabLaunchHoldEnvironmentKey =
        "OPENCAST_UI_TEST_SOUND_LAB_LAUNCH_HOLD_MILLISECONDS"
    private static let perEpisodeVoiceBoostModeValue = "perEpisode"
    private static let playEpisodeTraceArmingSecondsEnvironmentKey = "OPENCAST_PLAY_EPISODE_TRACE_ARMING_SECONDS"
    private static let nowPlayingDismissTraceArmingSecondsEnvironmentKey = "OPENCAST_NOW_PLAYING_DISMISS_TRACE_ARMING_SECONDS"
    private static let coldStartTraceArmingSecondsEnvironmentKey = "OPENCAST_COLD_START_TRACE_ARMING_SECONDS"
    private static let manyArtworkTraceArmingSecondsEnvironmentKey = "OPENCAST_MANY_ARTWORK_TRACE_ARMING_SECONDS"
    private static let manyArtworkPerformanceProbeEnvironmentKey = "OPENCAST_RUN_MANY_ARTWORK_PREVIEW_PERF_UI_TESTS"
    private static let manyArtworkPerformanceProbeFilePath = "/tmp/opencast-run-many-artwork-preview-perf-ui-tests"
    private static let longShowNotesColdStartProbeEnvironmentKey = "OPENCAST_RUN_LONG_SHOW_NOTES_COLD_START_UI_TESTS"
    private static let longShowNotesColdStartProbeFilePath = "/tmp/opencast-run-long-show-notes-cold-start-ui-tests"
    private static let thisAmericanLifeReviewerPathProbeEnvironmentKey = "OPENCAST_RUN_TAL_REVIEWER_PATH_UI_TESTS"
    private static let thisAmericanLifeReviewerPathProbeFilePath = "/tmp/opencast-run-tal-reviewer-path-ui-tests"

    /// Set while the app-icon picker test has an alternate icon applied so a
    /// mid-test failure still leaves the shared simulator on the primary icon.
    private var needsPrimaryAppIconRestore = false

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        if needsPrimaryAppIconRestore {
            needsPrimaryAppIconRestore = false
            await Self.restorePrimaryAppIcon()
        }
        try await super.tearDown()
    }

    @MainActor
    func testPrimaryTabsAreAvailableOnCompactWidth() throws {
        let app = makeCompletedOnboardingApp()
        app.launch()

        // The Library holds the playlists that replaced the Inbox, and is
        // where the app opens.
        let libraryTab = app.tabBars.buttons["Library"]
        XCTAssertTrue(libraryTab.existsOrWait(timeout: 5))
        XCTAssertTrue(libraryTab.isSelected)
        XCTAssertFalse(app.tabBars.buttons["Playlists"].exists)
        XCTAssertTrue(app.tabBars.buttons["Downloads"].exists)
        XCTAssertTrue(app.tabBars.buttons["Settings"].exists)
        XCTAssertTrue(app.tabBars.buttons["Search"].exists)
        XCTAssertFalse(app.tabBars.buttons["Inbox"].exists)
    }

    @MainActor
    func testSeededEpisodeActionsShareEpisodeOpensActivitySheet() throws {
        let app = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true
        )
        // The default seed plays a file:// fixture, which is never shareable.
        // Detail does not autoplay, so the unreachable https URL is harmless.
        app.launchEnvironment["OPENCAST_SEED_AUDIO_FILE_URL"] = "https://example.com/ui-test-episode.mp3"
        app.launch()

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        openEpisodeDetailFromContextMenu(inboxEpisode, in: app, named: "seeded inbox episode")

        let actionsButton = app.buttons["Episode Actions"].firstMatch
        assertExists(actionsButton, named: "Episode Actions menu", timeout: 8)
        actionsButton.tap()
        let shareEpisode = app.buttons["Share Episode"].firstMatch
        assertExists(shareEpisode, named: "Share Episode menu entry")
        shareEpisode.tap()

        assertEpisodeShareSheetThenDismiss(in: app, screenshotName: "episode_share_sheet")
    }

    /// An open menu must not rebuild as the playhead ticks: that collapsed
    /// the detail menu's Share entry before it could be tapped, and made the
    /// Now Playing menu pulse once a second.
    @MainActor
    func testSeededShareMenusHoldStillAndShareWhilePlaying() throws {
        let app = makeSeededApp(seedsCompletedDownload: true)
        // Playback uses the seeded download; the cached snapshot keeps an
        // https audio URL, so the episode stays shareable.
        app.launchEnvironment["OPENCAST_SEED_AUDIO_FILE_URL"] = "https://example.com/ui-test-episode.mp3"
        app.launch()

        openSeededNowPlaying(in: app)
        waitForPlaybackElapsed(playbackProgress(in: app), atLeast: 2, timeout: 10)

        app.buttons["More Actions"].tap()
        assertShareEntryHoldsStill(in: app, named: "Now Playing").tap()
        assertEpisodeShareSheetThenDismiss(in: app, screenshotName: "now_playing_share_while_playing_sheet")

        openCurrentEpisodeDetailFromNowPlaying(in: app)
        assertExists(app.buttons["Pause Episode"], named: "episode still playing in detail")
        let actionsButton = app.buttons["Episode Actions"].firstMatch
        assertHittable(actionsButton, named: "Episode Actions menu")
        actionsButton.tap()
        assertShareEntryHoldsStill(in: app, named: "episode detail").tap()
        assertEpisodeShareSheetThenDismiss(in: app, screenshotName: "episode_detail_share_while_playing_sheet")
    }

    @MainActor
    func testOpenEpisodeMenuRowsHoldStillWhenTheFirstProgressSaves() throws {
        let app = makeSeededApp(seedsCompletedDownload: true, seedsTranscriptionModel: true)
        app.launch()

        openSeededEpisodeDetail(in: app)
        assertExists(app.buttons["Pause Episode"], named: "episode playing in detail")
        let actionsButton = app.buttons["Episode Actions"].firstMatch
        assertHittable(actionsButton, named: "Episode Actions menu")
        actionsButton.tap()
        let generate = app.buttons["Generate Transcript"].firstMatch
        let deleteDownload = app.buttons["Delete Download"].firstMatch
        let clearProgress = app.buttons["Clear Progress"].firstMatch
        assertHittable(generate, named: "Generate Transcript menu action")
        assertExists(deleteDownload, named: "Delete Download menu action")
        assertExists(clearProgress, named: "Clear Progress menu action")
        XCTAssertFalse(clearProgress.isEnabled, "The episode has no progress record when its menu opens")
        XCTAssertTrue(waitForStableFrame(of: deleteDownload), "The menu should finish opening")
        let deleteDownloadFrame = deleteDownload.frame
        let generateFrame = generate.frame
        XCTAssertFalse(clearProgress.isEnabled, "The frames should be taken before the first progress save")

        let firstSave = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: clearProgress)
        XCTAssertEqual(XCTWaiter.wait(for: [firstSave], timeout: 60), .completed, "The first progress save enables Clear Progress")
        XCTAssertEqual(deleteDownload.frame, deleteDownloadFrame)
        XCTAssertEqual(generate.frame, generateFrame)
    }

    /// Fails if the open menu's "Share Episode" entry disappears across
    /// several playhead ticks (a menu rebuild), then returns it.
    @MainActor
    private func assertShareEntryHoldsStill(
        in app: XCUIApplication,
        named name: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        let shareEpisode = app.buttons["Share Episode"].firstMatch
        assertExists(shareEpisode, named: "\(name) Share Episode entry", file: file, line: line)

        let vanished = expectation(
            for: NSPredicate { object, _ in
                guard let element = object as? XCUIElement else {
                    return false
                }
                return !element.exists
            },
            evaluatedWith: shareEpisode
        )
        vanished.isInverted = true
        wait(for: [vanished], timeout: 3.5)
        assertHittable(shareEpisode, named: "\(name) Share Episode after the playhead moved", file: file, line: line)
        return shareEpisode
    }

    /// Scopes to the remote share sheet: its Link Presentation caption
    /// carries the SharePreview title. On iOS 27 iPhone the sheet is a
    /// half-height card with no close button.
    @MainActor
    private func assertEpisodeShareSheetThenDismiss(
        in app: XCUIApplication,
        screenshotName: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let shareSheet = app.otherElements["ShareSheet.RemoteContainerView"]
        let caption = shareSheet.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier == %@ AND label CONTAINS %@",
                "LP.CaptionBar.TopCaption",
                "Deterministic UI Episode"
            )
        ).firstMatch
        assertExists(caption, named: "share sheet captioned with the episode title", timeout: 10, file: file, line: line)
        attachSmokeScreenshot(named: screenshotName)

        let close = shareSheet.buttons["header.closeButton"]
        if close.exists {
            close.tap()
            // The launch's first share card comes from a cold remote host that
            // can drop a tap made as the card appears; Close works on a re-tap.
            if !caption.absentOrWait(timeout: 3), close.exists {
                close.tap()
            }
        } else {
            // Compact remote cards have no close button and expose an empty frame.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        }
        XCTAssertTrue(caption.absentOrWait(timeout: 5), "share sheet should dismiss", file: file, line: line)
    }

    @MainActor
    func testSeededEpisodeDiagnosticsSheetShowsSectionsAndReportActions() throws {
        let app = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true,
            seedsCompletedTranscript: true,
            seedsCompletedAdAnalysis: true
        )
        app.launch()

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        // The shared context-menu helper expects an enabled Detect Ads action,
        // which the seeded completed analysis replaces with the disabled
        // "Ads Detected" state; open the detail directly.
        inboxEpisode.press(forDuration: 1.2)
        let detailsAction = app.buttons["Go to Episode"]
        assertExists(detailsAction, named: "seeded inbox episode details context action")
        detailsAction.tap()
        assertExists(app.buttons["Play Episode"], named: "seeded episode detail")

        let actionsButton = app.buttons["Episode Actions"].firstMatch
        assertExists(actionsButton, named: "Episode Actions menu", timeout: 8)
        actionsButton.tap()

        let diagnosticsEntry = app.buttons["Episode Diagnostics"].firstMatch
        assertExists(diagnosticsEntry, named: "Episode Diagnostics menu entry")
        diagnosticsEntry.tap()

        assertScreen("Episode Diagnostics", named: "diagnostics sheet", in: app, timeout: 8, firstMatch: true)
        assertExists(app.buttons["Refresh Diagnostics"].firstMatch, named: "refresh diagnostics action")
        assertExists(app.buttons["Copy Report"].firstMatch, named: "copy report action")
        assertExists(app.buttons["Share Report"].firstMatch, named: "share report action")
        assertExists(app.buttons["Download & Share Audio"].firstMatch, named: "download and share audio action")

        // Completed analysis seeds the matching download too. Deeper
        // sections require scrolling the sheet list. LabeledContent rows
        // expose one combined "Label, Value" static text, so match by
        // containment.
        let completedDownloadRow = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Downloaded, 4.8 MB")
        ).firstMatch
        scrollDiagnosticsSheet(to: completedDownloadRow, in: app)
        assertExists(completedDownloadRow, named: "completed download state")
        let zoneMatrixHeader = app.staticTexts["Zone Matrix"].firstMatch
        scrollDiagnosticsSheet(to: zoneMatrixHeader, in: app)
        assertExists(zoneMatrixHeader, named: "zone matrix section")

        app.buttons["Done"].firstMatch.tap()
        assertExists(actionsButton, named: "episode detail after dismissing diagnostics", timeout: 8)
    }

    @MainActor
    func testSeededEpisodeDiagnosticsDownloadShareOpensActivitySheet() throws {
        let app = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true,
            seedsCompletedDownload: true
        )
        app.launch()

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        // The shared context-menu helper expects a Download action, which the
        // seeded completed download replaces; open the detail directly.
        inboxEpisode.press(forDuration: 1.2)
        let detailsAction = app.buttons["Go to Episode"]
        assertExists(detailsAction, named: "seeded inbox episode details context action")
        detailsAction.tap()
        assertExists(app.buttons["Play Episode"], named: "seeded episode detail")

        let actionsButton = app.buttons["Episode Actions"].firstMatch
        assertExists(actionsButton, named: "Episode Actions menu", timeout: 8)
        actionsButton.tap()
        let diagnosticsEntry = app.buttons["Episode Diagnostics"].firstMatch
        assertExists(diagnosticsEntry, named: "Episode Diagnostics menu entry")
        diagnosticsEntry.tap()
        assertScreen("Episode Diagnostics", named: "diagnostics sheet", in: app, timeout: 8, firstMatch: true)

        let shareButton = app.buttons["Download & Share Audio"].firstMatch
        assertExists(shareButton, named: "download and share audio action")
        shareButton.tap()

        // The seeded completed download shares immediately; the activity
        // sheet's header carries the sanitized hard-link filename, proving
        // the share file preparation end to end.
        // Link Presentation exposes this caption as Other on some iOS versions.
        // Keep the filename assertion scoped to the native activity header.
        let shareHeader = app.navigationBars["UIActivityContentView"].descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "UI Test Show - Deterministic UI Episode")
        ).firstMatch
        assertExists(shareHeader, named: "activity sheet with sanitized share filename", timeout: 10)
    }

    @MainActor
    private func scrollDiagnosticsSheet(to element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 where !element.exists {
            app.swipeUp()
        }
    }

    @MainActor
    func testSearchTabFindsSeededEpisodeAndRecordsRecentQuery() throws {
        let app = makeSeededApp(forcesDarkMode: false, forcesLightMode: true)
        app.launch()

        openSection("Search", in: app)
        let searchField = app.searchFields.firstMatch
        assertExists(searchField, named: "Search tab field")
        assertExists(app.keyboards.firstMatch, named: "keyboard opened by Search tab")
        searchField.typeText("Deterministic UI Episode\n")

        assertExists(seededEpisodeRow(in: app), named: "seeded episode search result", timeout: 20)

        searchField.tap()
        let clearButton = searchField.buttons["Clear text"].firstMatch
        assertExists(clearButton, named: "Search clear button")
        clearButton.tap()
        assertExists(app.staticTexts["Recently Searched"], named: "recent searches section")
        assertExists(app.buttons["Deterministic UI Episode"], named: "recorded recent search")
    }

    @MainActor
    func testSearchRevampSeededScopesEvidenceAndRelaunch() throws {
        // Podcast Actions is a long system menu; while it is open XCUITest can
        // wait its full 60 s for animations to idle before each tap, and this
        // test opens it twice across relaunches.
        executionTimeAllowance = 600
        let app = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true,
            seedsCompletedDownload: true,
            seedsCompletedTranscript: true
        )
        app.launchEnvironment["OPENCAST_UI_TEST_CLOUDKIT_ACCOUNT_STATUS"] =
            "noAccount"
        app.launchEnvironment["OPENCAST_UI_TEST_REFRESH_SEED_FEED"] = "1"
        app.launch()

        openLibrary(in: app)
        let refreshedSubscription = seededSubscriptionRow(in: app)
        assertExists(refreshedSubscription, named: "seeded show for feed refresh")
        refreshedSubscription.tap()
        let refreshActions = app.buttons["Podcast Actions"]
        assertExists(refreshActions, named: "podcast actions for feed refresh")
        refreshActions.tap()
        let refreshButton = app.buttons["Refresh"].firstMatch
        assertExists(refreshButton, named: "feed refresh action")
        refreshButton.tap()

        var searchField = openGlobalSearch(in: app)
        searchField.typeText("Refresh Boundary Signal")
        let refreshedResult = seededEpisodeRow(in: app)
        assertExists(
            refreshedResult,
            named: "refresh-updated global result",
            timeout: 20
        )
        XCTAssertTrue(refreshedResult.label.contains("Refresh Boundary Signal"))
        attachSmokeScreenshot(named: "search_revamp_feed_refresh")

        clearSearchFieldForRevampSmoke(searchField)
        searchField = openGlobalSearch(in: app)
        searchField.typeText("Determinstic UI Episode")
        assertExists(
            seededEpisodeRow(in: app),
            named: "typo-corrected global result",
            timeout: 20
        )

        clearSearchFieldForRevampSmoke(searchField)
        searchField = openGlobalSearch(in: app)
        searchField.typeText("missing replacement query")
        clearSearchFieldForRevampSmoke(searchField)
        searchField = openGlobalSearch(in: app)
        searchField.typeText("Seed Sponsor")
        assertExists(
            seededEpisodeRow(in: app),
            named: "transcript-only global result after rapid replacement",
            timeout: 20
        )
        attachSmokeScreenshot(named: "search_revamp_global_transcript")

        clearSearchFieldForRevampSmoke(searchField)
        assertExists(
            app.staticTexts["No Recent Searches"],
            named: "unchanged blank-query state"
        )

        app.terminate()
        app.launch()
        searchField = openGlobalSearch(in: app)
        searchField.typeText("Seed Sponsor")
        assertExists(
            seededEpisodeRow(in: app),
            named: "transcript-only result after relaunch",
            timeout: 20
        )

        app.terminate()
        app.launch()
        openLibrary(in: app)
        let subscription = seededSubscriptionRow(in: app)
        assertExists(subscription, named: "seeded show for scoped search")
        subscription.tap()
        let podcastActions = app.buttons["Podcast Actions"]
        assertExists(podcastActions, named: "podcast actions for scoped search")
        podcastActions.tap()
        app.buttons["Search"].firstMatch.tap()
        searchField = presentedSearchField(
            in: app,
            navigationBarTitle: "UI Test Show"
        )
        // Search scopes are presented only after the field has content on the
        // current iOS 27 search presentation.
        searchField.typeText("show notes")
        let showFullTextScope = app.buttons["Full Text"].firstMatch
        assertExists(showFullTextScope, named: "show full-text scope")
        showFullTextScope.tap()
        assertExists(
            seededEpisodeRow(in: app),
            named: "show-notes result in show scope",
            timeout: 20
        )

        app.terminate()
        app.launch()
        openSection("Downloads", in: app)
        let downloadSearch = toolbarButton("Search", in: "Downloads", of: app)
        assertExists(downloadSearch, named: "downloads search button")
        downloadSearch.tap()
        searchField = presentedSearchField(
            in: app,
            navigationBarTitle: "Downloads"
        )
        searchField.typeText("Seed Sponsor")
        let downloadFullTextScope = app.buttons["Full Text"].firstMatch
        assertExists(downloadFullTextScope, named: "downloads full-text scope")
        downloadFullTextScope.tap()
        assertExists(
            seededEpisodeRow(in: app),
            named: "transcript-only result in download scope",
            timeout: 20
        )
        attachSmokeScreenshot(named: "search_revamp_download_transcript")
    }

    @MainActor
    func testDiscoverResultOpensAPreviewThatSubscribesOnlyFromItsButton() throws {
        let app = makeCompletedOnboardingApp()
        app.launchEnvironment["OPENCAST_UI_TEST_DIRECTORY_FIXTURE"] = "1"
        app.launch()

        let searchField = openGlobalSearch(in: app)
        searchField.typeText("preview")
        let discoverScope = app.buttons["Discover"].firstMatch
        assertExists(discoverScope, named: "Discover scope")
        discoverScope.tap()

        let result = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "UI Test Preview Show")).firstMatch
        let addedResult = app.buttons["UI Test Preview Show, In Library"]
        let closePreview = app.buttons["Podcast Preview Close"]
        assertHittable(result, named: "fixture directory result", timeout: 10)
        result.tap()
        assertExists(app.staticTexts["Preview Fixture Episode 5"], named: "newest episode in the preview", timeout: 20)
        closePreview.tap()
        assertDoesNotExist(closePreview, named: "preview after closing it", timeout: 5)
        assertDoesNotExist(addedResult, named: "result marked added before subscribing", timeout: 2)

        result.tap()
        let subscribe = app.buttons["Podcast Preview Subscribe"]
        assertExists(subscribe, named: "preview Subscribe button", timeout: 20)
        let subscribeEnabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: subscribe)
        XCTAssertEqual(XCTWaiter.wait(for: [subscribeEnabled], timeout: 20), .completed, "Subscribe should wait for the feed")
        subscribe.tap()
        assertExists(app.buttons["Go to Show"], named: "Go to Show after subscribing", timeout: 20)
        closePreview.tap()
        assertExists(addedResult, named: "result marked added after subscribing", timeout: 10)
    }

    @MainActor
    func testSlowICloudAccountCheckDoesNotHoldOnboarding() throws {
        let app = makeOnboardingApp(forcesDarkMode: false)
        app.launchEnvironment["OPENCAST_UI_TEST_CLOUDKIT_ACCOUNT_STATUS_DELAY_MILLISECONDS"] = "45000"
        app.launch()

        // Onboarding needs nothing from iCloud, so it is up long before a
        // slow account check answers.
        assertExists(
            app.staticTexts["Welcome to Unspliced!"],
            named: "onboarding welcome during a slow iCloud account check",
            timeout: 20
        )
    }

    @MainActor
    func testEmptyLibraryNamesTheICloudAccountCheckWhileItIsPending() throws {
        let app = makeCompletedOnboardingApp()
        app.launchEnvironment["OPENCAST_UI_TEST_CLOUDKIT_ACCOUNT_STATUS_DELAY_MILLISECONDS"] = "30000"
        // Patience longer than the delay, so this run waits the check out.
        app.launchEnvironment["OPENCAST_UI_TEST_CLOUDKIT_ACCOUNT_STATUS_PATIENCE_MILLISECONDS"] = "60000"
        app.launch()

        openLibrary(in: app)
        // While the account check is outstanding the empty Library says what
        // it is waiting for, not the label of the step that ran before it.
        assertExists(app.staticTexts["Checking iCloud"], named: "account check label during a slow iCloud check")
        XCTAssertFalse(
            app.staticTexts["Cleaning Up Sync"].exists,
            "The duplicate-repair label must not stand in for the iCloud account check."
        )
        assertExists(
            app.staticTexts["No Subscriptions"],
            named: "empty Library once the account check answers",
            timeout: 45
        )
    }

    @MainActor
    func testEmptyLibraryStopsWaitingForAnICloudAccountCheckThatDoesNotAnswer() throws {
        let app = makeCompletedOnboardingApp()
        // No answer for the length of the test: only the app's own patience
        // can bring the empty state back.
        app.launchEnvironment["OPENCAST_UI_TEST_CLOUDKIT_ACCOUNT_STATUS_DELAY_MILLISECONDS"] = "600000"
        app.launch()

        openLibrary(in: app)
        assertExists(
            app.staticTexts["No Subscriptions"],
            named: "empty Library while the iCloud account check is still unanswered",
            timeout: 40
        )
        assertExists(
            app.buttons["Library Empty Add Podcast"],
            named: "Add Podcast while the iCloud account check is still unanswered"
        )
    }

    @MainActor
    func testFirstLaunchOnboardingScreenshotsOPMLSkipAndPodcastSetup() throws {
        let app = makeOnboardingApp(forcesDarkMode: true)
        app.launchEnvironment["OPENCAST_UI_TEST_DIRECTORY_FIXTURE"] = "1"
        app.launch()

        assertExists(app.staticTexts["Welcome to Unspliced!"], named: "onboarding welcome")
        assertExists(app.staticTexts["No third-party analytics"], named: "no third-party analytics pitch")
        assertExists(elementContaining(label: "View Source on GitHub", in: app), named: "source pitch link")
        assertExists(app.staticTexts["No ads of our own"], named: "no ads of our own pitch")
        attachSmokeScreenshot(named: "onboarding_welcome_dark")

        app.buttons["Continue"].tap()
        assertExists(app.buttons["Import OPML"], named: "Import OPML button")
        assertExists(app.buttons["Skip"], named: "Skip OPML onboarding action")
        app.buttons["Apple Podcasts Export Shortcut"].tap()
        assertExists(
            app.staticTexts["This iCloud Shortcut helps export your Apple Podcasts subscriptions into an OPML file that Unspliced can import."],
            named: "Apple Podcasts Shortcut explainer"
        )
        assertExists(app.buttons["Open Shortcut"], named: "Open Shortcut link")
        attachSmokeScreenshot(named: "onboarding_opml_import_dark")

        app.buttons["Skip"].tap()
        assertExists(app.staticTexts["Find Podcasts"], named: "Find Podcasts onboarding screen")
        let searchField = app.textFields["Podcast name or feed URL"]
        assertExists(searchField, named: "onboarding podcast search field")
        assertExists(app.staticTexts["Suggested Shows"], named: "suggested shows section")
        assertExists(app.buttons["This American Life, This American Life"], named: "This American Life suggestion row")
        assertExists(app.buttons["The Rest Is Science, Goalhanger"], named: "The Rest Is Science suggestion row")
        searchField.tap()
        searchField.typeText("preview\n")
        assertExists(app.staticTexts["Find Podcasts"], named: "onboarding stays visible after keyboard search submit")
        XCTAssertFalse(app.buttons["Add This American Life"].exists)
        assertExists(app.buttons["UI Test Preview Show, UI Test Author"], named: "fixture directory result row", timeout: 10)
        attachSmokeScreenshot(named: "onboarding_podcast_setup_dark")

        // The Whisper model ships with the app: no download step.
        app.buttons["Continue"].tap()
        assertExists(app.staticTexts["New Episode Alerts"], named: "notification onboarding screen")
        XCTAssertFalse(app.buttons["Install Model"].exists)
        assertExists(app.buttons["Enable Notifications"], named: "Enable Notifications onboarding action")
        attachSmokeScreenshot(named: "onboarding_notification_setup_dark")

        app.buttons["Done"].tap()
        assertExists(app.buttons["Add This American Life"], named: "fallback sample confirmation action")
        assertExists(
            elementContaining(label: "Unspliced will add This American Life", in: app),
            named: "fallback sample confirmation copy"
        )
    }

    @MainActor
    func testSettingsDebugRunOnboardingScreenshotsAndKeepsSubscriptions() throws {
        let app = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true
        )
        app.launch()

        openSettingsScreen("Diagnostics", in: app)
        let runOnboardingButton = app.buttons["Run Onboarding"]
        scrollUntilHittable(runOnboardingButton, in: app)
        attachSmokeScreenshot(named: "settings_debug_run_onboarding")

        runOnboardingButton.tap()
        assertExists(app.staticTexts["Welcome to Unspliced!"], named: "debug onboarding welcome")
        attachSmokeScreenshot(named: "settings_debug_onboarding_welcome_light")

        app.buttons["Continue"].tap()
        app.buttons["Skip"].tap()
        assertExists(app.staticTexts["Find Podcasts"], named: "debug podcast setup")
        assertExists(app.textFields["Podcast name or feed URL"], named: "debug onboarding podcast search field")
        assertExists(app.staticTexts["Your Podcasts"], named: "debug imported podcasts section")
        assertExists(app.staticTexts["UI Test Show"], named: "debug existing subscription")
        XCTAssertFalse(app.staticTexts["Suggested Shows"].exists)
        attachSmokeScreenshot(named: "settings_debug_onboarding_podcast_setup_light")
        app.buttons["Continue"].tap()
        assertExists(app.staticTexts["New Episode Alerts"], named: "debug notification setup")
        attachSmokeScreenshot(named: "settings_debug_onboarding_notification_setup_light")
        app.buttons["Done"].tap()

        openLibrary(in: app)
        assertExists(seededSubscriptionRow(in: app), named: "seeded subscription after debug onboarding")
    }

    @MainActor
    func testFirstTimeOnboardingNotificationPageDismissesOnboarding() throws {
        let app = makeOnboardingApp(forcesDarkMode: false, seedsLibrary: true)
        app.launch()

        assertExists(app.staticTexts["Welcome to Unspliced!"], named: "clean onboarding welcome", timeout: 20)
        assertExists(app.staticTexts["1 subscription restored"], named: "iCloud restore notification", timeout: 10)
        attachSmokeScreenshot(named: "onboarding_imported_subscription_notice_light")
        app.buttons["Continue"].tap()
        assertExists(app.buttons["Skip"], named: "Skip OPML onboarding action")
        app.buttons["Skip"].tap()
        assertExists(app.staticTexts["Find Podcasts"], named: "Find Podcasts onboarding screen")
        assertExists(app.staticTexts["Your Podcasts"], named: "imported podcasts onboarding section")
        assertExists(app.staticTexts["UI Test Show"], named: "imported subscription row")
        attachSmokeScreenshot(named: "onboarding_imported_podcast_setup_light")
        app.buttons["Continue"].tap()
        assertExists(app.staticTexts["New Episode Alerts"], named: "notification onboarding screen")
        app.buttons["Done"].tap()

        XCTAssertTrue(
            app.staticTexts["New Episode Alerts"].absentOrWait(timeout: 10),
            "Onboarding should dismiss after the final notification page."
        )
        openAllPlaylist(in: app)
        XCTAssertFalse(app.staticTexts["New Episode Alerts"].exists)
    }

    @MainActor
    func testForcedAppleSpeechDiagnosticsSectionScreenshots() throws {
        // Simulators render the Apple diagnostics surface through the DEBUG
        // fake-assets provider for screenshot + copy evidence, dark and light.
        for forcesDarkMode in [true, false] {
            let app = makeSeededApp(forcesDarkMode: forcesDarkMode, forcesLightMode: !forcesDarkMode)
            app.launchArguments.append("--opencast-apple-speech-fake-assets=installed")
            app.launchEnvironment["OPENCAST_APPLE_SPEECH_FAKE_ASSETS"] = "installed"
            app.launch()

            openSettingsScreen("Transcription", in: app)
            assertExists(app.switches["Use Apple Transcription"], named: "Apple transcription toggle")
            let modelManagementAvailable = NSPredicate { object, _ in
                guard let app = object as? XCUIApplication else {
                    return false
                }
                // The Fast/Accurate picker heads the Whisper section.
                return app.buttons["Accurate"].exists
            }
            let modelManagementExpectation = XCTNSPredicateExpectation(
                predicate: modelManagementAvailable,
                object: app
            )
            XCTAssertEqual(
                XCTWaiter.wait(for: [modelManagementExpectation], timeout: 10),
                .completed,
                "Expected the Transcription screen to expose Whisper model management."
            )
            scrollUntilExists(app.staticTexts["Apple Speech"], in: app)
            assertExists(app.staticTexts["Apple Speech"], named: "Apple speech section")
            let installedStatus = elementContaining(label: "Installed", in: app)
            scrollUntilExists(installedStatus, in: app)
            assertExists(installedStatus, named: "Apple speech installed status")
            assertExists(app.buttons["Check Speech Assets"], named: "Check Speech Assets action")
            attachSmokeScreenshot(named: forcesDarkMode ? "settings_transcription_dark" : "settings_transcription_light")
            app.terminate()
        }
    }

    @MainActor
    func testSeededInboxEpisodeCanOpenPlayer() throws {
        let app = makeSeededApp()
        app.launch()

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        XCTAssertTrue(inboxEpisode.existsOrWait(timeout: 5))
        XCTAssertTrue(app.staticTexts["Deterministic UI Episode"].exists)
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        XCTAssertTrue(playbackProgress(in: app).existsOrWait(timeout: 5))
        XCTAssertTrue(app.buttons["Pause"].exists || app.buttons["Play"].exists)

        openCurrentEpisodeDetailFromNowPlaying(in: app)
        let playbackControl = episodePlaybackControl(in: app)
        assertExists(playbackControl, named: "episode playback control")
        assertExists(app.buttons["Pause Episode"], named: "Pause Episode control")
        XCTAssertTrue(app.staticTexts["Show Notes"].exists)

        playbackControl.tap()
        assertExists(app.buttons["Play Episode"], named: "Play Episode after pausing")
        episodePlaybackControl(in: app).tap()
        assertExists(app.buttons["Pause Episode"], named: "Pause Episode after resuming")

        let artwork = app.buttons["Episode Artwork"]
        assertHittable(artwork, named: "episode artwork")
        artwork.tap()
        let zoomableArtwork = app.descendants(matching: .any)
            .matching(identifier: "Zoomable Episode Artwork")
            .firstMatch
        assertHittable(zoomableArtwork, named: "zoomable episode artwork")
        XCTAssertEqual(zoomableArtwork.elementType, .image)
        XCTAssertEqual(zoomableArtwork.label, "Artwork for Deterministic UI Episode")
        XCTAssertEqual(zoomableArtwork.value as? String, "100%")
        zoomableArtwork.pinch(withScale: 2, velocity: 1)
        let resetZoom = app.buttons["Reset Zoom"]
        assertExists(resetZoom, named: "Reset Zoom after magnifying artwork")
        zoomableArtwork.swipeLeft()
        resetZoom.tap()
        assertDoesNotExist(resetZoom, named: "Reset Zoom at default scale")
        tapBackButton(in: app)
        assertExists(episodePlaybackControl(in: app), named: "episode detail after closing artwork")
    }

    @MainActor
    func testSeededBadAudioURLShowsPlaybackFailedAlert() throws {
        let app = makeSeededApp(seedsBadAudioURL: true)
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()

        let alert = app.alerts["Playback Failed"]
        assertExists(alert, named: "Playback Failed alert", timeout: 10)
        XCTAssertTrue(alert.staticTexts.element(boundBy: 1).exists)
        alert.buttons["OK"].tap()
        assertExists(inboxEpisode, named: "seeded inbox episode after failed playback")
        XCTAssertTrue(alert.absentOrWait(timeout: 5))
        // An asynchronous playback failure can leave Now Playing above Inbox.
        if nowPlayingOverlay(in: app).exists {
            dismissNowPlayingOverlay(in: app)
        }
        assertHittable(inboxEpisode, named: "episode available for another failed playback attempt")
        inboxEpisode.tap()
        assertExists(alert, named: "repeated Playback Failed alert", timeout: 10)
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.absentOrWait(timeout: 5))
    }

    @MainActor
    func testPrivateNotesDefaultOffAndEmptyDetailsUnchanged() throws {
        let app = makeSeededApp()
        app.launch()
        openAllPlaylist(in: app)
        let row = seededEpisodeRow(in: app)
        assertExists(row, named: "seeded episode")
        row.tap()
        assertNowPlayingOverlay(in: app)
        XCTAssertFalse(app.buttons["Add Timestamped Note"].exists)
        assertMoreMenuHidesPrivateNotes(in: app)
        openCurrentEpisodeDetailFromNowPlaying(in: app)
        XCTAssertFalse(app.staticTexts["Private Notes"].exists)
        XCTAssertFalse(app.buttons["Share Private Notes"].exists)
    }

    @MainActor
    func testEpisodeMenuCreatesWholeEpisodeNoteWithButtonsOff() throws {
        let app = makeSeededApp()
        app.launch()
        openAllPlaylist(in: app)
        let row = seededEpisodeRow(in: app)
        assertExists(row, named: "seeded episode")
        openEpisodeDetailFromContextMenu(row, in: app, named: "seeded episode")
        app.buttons["Episode Actions"].firstMatch.tap()
        app.buttons["Add Whole Episode Note"].tap()
        let editor = app.textViews["Episode Note Text"]
        assertExists(editor, named: "episode note editor")
        XCTAssertFalse(app.buttons["Add Timestamped Note"].exists)
        editor.tap()
        editor.typeText("Whole note from episode page")
        app.buttons["Save Episode Note"].tap()
        let saved = privateNote("Whole note from episode page", in: app)
        assertExists(saved, named: "whole episode note")
        assertExists(app.staticTexts["Private Notes"], named: "Private Notes heading")
        app.buttons["Episode Actions"].firstMatch.tap()
        app.buttons["Add Whole Episode Note"].tap()
        assertExists(editor, named: "existing episode note editor")
        XCTAssertEqual(editor.value as? String, "Whole note from episode page")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        openSettingsScreen("Delete Data", in: app)
        let deleteAll = app.buttons["Delete All Private Notes"].firstMatch
        // One tap, once the pushed screen has settled; no product defect
        // makes the first tap miss.
        assertHittable(deleteAll, named: "delete all notes action")
        XCTAssertTrue(waitForStableFrame(of: deleteAll), "Delete Data should finish its push before the tap")
        deleteAll.tap()
        let confirmation = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Delete All Private Notes", "Delete All Private Notes")).firstMatch
        assertExists(confirmation, named: "bulk note deletion confirmation")
        confirmation.tap()
        app.tabBars.buttons["Library"].tap()
        assertExists(app.buttons["Episode Actions"], named: "episode details retained after switching tabs")
        assertDoesNotExist(saved, named: "deleted whole episode note")
        XCTAssertFalse(app.staticTexts["Private Notes"].exists)
    }

    @MainActor
    func testWholeEpisodeNoteCanBeCreatedEditedAndDeleted() throws {
        let app = makeSeededApp()
        app.launch()
        setPrivateNoteButtons(true, in: app)
        openAllPlaylist(in: app)
        seededEpisodeRow(in: app).tap()
        assertNowPlayingOverlay(in: app)
        openPrivateNotesSheet(in: app)
        assertExists(app.staticTexts["No Notes Yet"], named: "empty notes sheet")
        let addEpisodeNote = app.buttons["Add Whole Episode Note"]
        assertExists(addEpisodeNote, named: "add episode note row")
        addEpisodeNote.tap()
        let editor = app.textViews["Episode Note Text"]
        assertExists(editor, named: "whole episode editor")
        editor.tap()
        editor.typeText("Whole episode fixture")
        app.buttons["Save Episode Note"].tap()
        let note = privateNote("Whole episode fixture", in: app)
        assertExists(note, named: "whole episode note row")
        assertDoesNotExist(addEpisodeNote, named: "add row once the episode note exists")
        // The heading area, not the text: the whole card opens the editor.
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.2)).tap()
        assertExists(editor, named: "prefilled editor")
        XCTAssertEqual(editor.value as? String, "Whole episode fixture")
        editor.tap()
        editor.typeText(" updated")
        app.buttons["Save Episode Note"].tap()
        let updated = privateNote("Whole episode fixture updated", in: app)
        assertExists(updated, named: "updated note")
        XCTAssertEqual(app.buttons.matching(identifier: "Whole episode fixture updated").count, 1)
        updated.swipeLeft()
        let delete = app.buttons["Delete"]
        assertExists(delete, named: "Delete swipe action")
        delete.tap()
        assertDoesNotExist(updated, named: "deleted whole episode note")
        assertExists(app.staticTexts["No Notes Yet"], named: "empty notes sheet after deletion")
        assertExists(addEpisodeNote, named: "add row after deleting the episode note")
    }

    @MainActor
    func testPrivateNotesSaveVisibilityAndDeletion() throws {
        // Each note opens the More menu first, which runs past 3 minutes.
        executionTimeAllowance = 600
        let app = makeSeededApp(audioDurationSeconds: 600)
        app.launch()
        setPrivateNoteButtons(true, in: app)
        openAllPlaylist(in: app)
        let row = seededEpisodeRow(in: app)
        assertExists(row, named: "seeded episode")
        row.tap()
        assertNowPlayingOverlay(in: app)
        let overlay = nowPlayingOverlay(in: app)
        XCTAssertFalse(app.buttons["Show Episode Notes"].exists)
        XCTAssertFalse(app.buttons["Add Episode Note"].exists)
        assertExists(overlay.buttons["Pause"], named: "playing before adding a note")
        addNoteFromMoreMenu(in: app)
        let editor = app.textViews["Episode Note Text"]
        assertExists(editor, named: "note editor after one tap")
        editor.tap()
        editor.typeText("Private note UI fixture")
        app.buttons["Save Episode Note"].tap()
        assertExists(overlay.buttons["Pause"], named: "playback resumed after saving")
        addNoteFromMoreMenu(in: app)
        assertExists(editor, named: "cancelled note editor")
        editor.tap()
        editor.typeText("Discard this draft")
        app.buttons["Cancel"].tap()
        assertExists(overlay.buttons["Pause"], named: "playback resumed after cancelling")
        addNoteFromMoreMenu(in: app)
        assertExists(editor, named: "empty note editor")
        app.navigationBars["Add Private Note"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        assertExists(overlay.buttons["Pause"], named: "playback resumed after dismissing an empty draft")
        overlay.buttons["Pause"].tap()
        assertExists(overlay.buttons["Play"], named: "paused before the second note")
        let progress = playbackProgress(in: app)
        progress.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            .press(forDuration: 0.08, thenDragTo: progress.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
        addNoteFromMoreMenu(in: app)
        assertExists(editor, named: "editor while already paused")
        editor.tap()
        editor.typeText("Second note fixture")
        app.buttons["Save Episode Note"].tap()
        assertExists(overlay.buttons["Play"], named: "previously paused playback stays paused")
        attachSmokeScreenshot(named: "private_notes_now_playing")

        openPrivateNotesSheet(in: app)
        assertExists(privateNote("Private note UI fixture", in: app), named: "first saved note in the sheet")
        assertExists(privateNote("Second note fixture", in: app), named: "second saved note in the sheet")
        assertExists(app.buttons["Add Whole Episode Note"], named: "add episode note row in the sheet")
        attachSmokeScreenshot(named: "private_notes_sheet")
        assertExists(app.buttons["Share Private Notes"], named: "share notes in the sheet")
        app.buttons["Share Private Notes"].tap()
        assertEpisodeShareSheetThenDismiss(in: app, screenshotName: "private_notes_playback_share_sheet")
        let seekButtons = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Play from"))
        XCTAssertEqual(seekButtons.count, 2)
        seekButtons.element(boundBy: 1).tap()
        XCTAssertTrue(app.navigationBars["Private Notes"].waitForNonExistence(timeout: 5), "seeking from a note closes the sheet")
        assertExists(overlay.buttons["Pause"], named: "seeking from a note plays")

        dismissNowPlayingOverlay(in: app)
        setPrivateNoteButtons(false, in: app)
        openAllPlaylist(in: app)
        app.buttons["Open Now Playing"].tap()
        assertNowPlayingOverlay(in: app)
        XCTAssertFalse(app.buttons["Add Timestamped Note"].exists)
        assertMoreMenuHidesPrivateNotes(in: app)

        openCurrentEpisodeDetailFromNowPlaying(in: app)
        let saved = privateNote("Private note UI fixture", in: app)
        scrollClearOfMiniPlayer(saved, in: app)
        assertExists(saved, named: "note in episode details")
        assertExists(app.staticTexts["Private Notes"], named: "Private Notes heading")
        let share = app.buttons["Share Private Notes"]
        assertExists(share, named: "share notes in episode details")
        attachSmokeScreenshot(named: "private_notes_episode_details")
        share.tap()
        assertEpisodeShareSheetThenDismiss(in: app, screenshotName: "private_notes_share_sheet")
        let detailSeek = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Play from")).firstMatch
        assertHittable(detailSeek, named: "seek button on a detail card")
        detailSeek.tap()
        XCTAssertFalse(editor.waitForExistence(timeout: 2), "seeking from a detail card must not open the editor")
        saved.tap()
        assertExists(editor, named: "timestamped note editor from a card tap")
        XCTAssertEqual(editor.value as? String, "Private note UI fixture")
        editor.tap()
        editor.typeText(" updated")
        app.buttons["Save Episode Note"].tap()
        let edited = privateNote("Private note UI fixture updated", in: app)
        assertExists(edited, named: "edited timestamped note")
        for note in [edited, privateNote("Second note fixture", in: app)] {
            note.press(forDuration: 1)
            let delete = app.buttons["Delete Episode Note"]
            assertExists(delete, named: "Delete Note menu action")
            delete.tap()
            assertDoesNotExist(note, named: "deleted note")
        }
        XCTAssertFalse(app.staticTexts["Private Notes"].exists)
    }

    @MainActor
    func testPrivateNotesLibraryFollowsToggleAndSearches() throws {
        let app = makeSeededApp()
        app.launch()
        let notesRow = app.buttons.matching(identifier: "Library Notes Row").firstMatch
        openLibrary(in: app)
        assertExists(libraryPlaylistsRow(in: app), named: "Library Playlists row")
        assertDoesNotExist(notesRow, named: "Library Notes row before any note, toggle off")

        openAllPlaylist(in: app)
        openEpisodeDetailFromContextMenu(seededEpisodeRow(in: app), in: app, named: "seeded episode")
        app.buttons["Episode Actions"].firstMatch.tap()
        app.buttons["Add Whole Episode Note"].tap()
        let editor = app.textViews["Episode Note Text"]
        assertExists(editor, named: "episode note editor")
        editor.tap()
        editor.typeText("Library note about lighthouses")
        app.buttons["Save Episode Note"].tap()
        let note = privateNote("Library note about lighthouses", in: app)
        assertExists(note, named: "whole episode note on the episode page")

        openLibrary(in: app)
        assertExists(libraryPlaylistsRow(in: app), named: "Library Playlists row with a note, toggle off")
        assertDoesNotExist(notesRow, named: "Library Notes row with a note, toggle off")

        setPrivateNoteButtons(true, in: app)
        openLibrary(in: app)
        assertLibraryCollectionRowValue(of: notesRow, is: "1", named: "Library Notes row")
        attachSmokeScreenshot(named: "notes-library-row")
        notesRow.tap()
        let notesBar = app.navigationBars["Notes"]
        assertScreen("Notes", named: "Notes screen", in: app)
        assertExists(notesBar.buttons["Library"], named: "Notes screen's back button to the Library")
        assertDoesNotExist(notesBar.buttons["Playlists"], named: "Playlists collection behind Notes")
        let notesList = libraryContainer("Notes Library List", in: app)
        assertExists(notesList, named: "Notes library list")
        let header = notesList.buttons["notes-library-episode-ui-test-episode-1"].firstMatch
        let libraryNote = notesList.buttons["Library note about lighthouses"].firstMatch
        assertExists(header, named: "seeded episode header")
        assertExists(libraryNote, named: "note under its episode header")
        XCTAssertLessThan(header.frame.midY, libraryNote.frame.midY, "The episode header should lead its notes")
        attachSmokeScreenshot(named: "notes-library-grouped")

        let searchField = app.searchFields.firstMatch
        if !searchField.waitForExistence(timeout: 2) {
            pullDownToSearch(in: app)
        }
        assertHittable(searchField, named: "Notes search field")
        searchField.tap()
        searchField.typeText("lighthouses")
        assertExists(libraryNote, named: "note matching the search")
        attachSmokeScreenshot(named: "notes-library-search")
        let clearButton = searchField.buttons["Clear text"].firstMatch
        assertExists(clearButton, named: "Notes search clear button")
        clearButton.tap()
        searchField.typeText("zzqq")
        assertExists(elementContaining(label: "No Results", in: app), named: "no search results")
        assertDoesNotExist(libraryNote, named: "note under a search that misses it")
        clearButton.tap()
        assertExists(libraryNote, named: "note after clearing the search")
        let closeSearch = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Close", "Cancel")).firstMatch
        assertHittable(closeSearch, named: "Notes search close button")
        closeSearch.tap()

        let sortMenu = app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "Notes Sort Menu", "Sort By")
        ).firstMatch
        assertHittable(sortMenu, named: "Notes sort menu")
        sortMenu.tap()
        let showOrder = app.buttons.matching(NSPredicate(format: "label == %@", "Show")).firstMatch
        assertHittable(showOrder, named: "Show sort order")
        showOrder.tap()
        XCTAssertTrue(showOrder.waitForNonExistence(timeout: 5), "The sort menu should close after choosing Show")
        assertExists(libraryNote, named: "note under the Show sort")

        assertHittable(header, named: "seeded episode header under the Show sort")
        header.tap()
        assertExists(app.buttons["Episode Actions"], named: "episode detail opened from the Notes header")
        tapBackButton(in: app)
        assertScreen("Notes", named: "Notes screen after leaving episode detail", in: app)
        tapBackButton(in: app)
        assertExists(notesRow, named: "Library Notes row after leaving Notes")

        setPrivateNoteButtons(false, in: app)
        openLibrary(in: app)
        assertExists(libraryPlaylistsRow(in: app), named: "Library Playlists row after turning the toggle off")
        assertDoesNotExist(notesRow, named: "Library Notes row after turning the toggle off", timeout: 5)
    }

    @MainActor
    func testPrivateNotesLibraryRowNeedsNotesInEmptyLibrary() throws {
        let app = makeSeededApp(seedsPlaylists: true)
        app.launch()
        let notesRow = app.buttons.matching(identifier: "Library Notes Row").firstMatch
        setPrivateNoteButtons(true, in: app)
        openLibrary(in: app)
        assertLibraryCollectionRowValue(of: notesRow, is: "", named: "Library Notes row with no notes beside a show")

        let podcastRow = seededSubscriptionRow(in: app)
        assertExists(podcastRow, named: "seeded library podcast row")
        podcastRow.swipeLeft()
        let removeButton = app.buttons["Remove Podcast Swipe Action"]
        assertExists(removeButton, named: "Unsubscribe swipe action")
        removeButton.tap()
        let confirmButton = unsubscribeConfirmationButton(in: app)
        assertExists(confirmButton, named: "Unsubscribe confirmation action")
        confirmButton.tap()

        assertExists(app.staticTexts["No Subscriptions"], named: "empty Library after removing its only show")
        assertExists(libraryPlaylistsRow(in: app), named: "Library Playlists row that outlives its show")
        assertDoesNotExist(notesRow, named: "Library Notes row with no notes in the empty Library", timeout: 5)
    }

    /// The fork's Library lists playlists under a Playlists section rather
    /// than upstream's collection row.
    @MainActor
    private func libraryPlaylistsRow(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts["Playlists"].firstMatch
    }

    /// The Notes row exposes its count as the value, empty at zero.
    @MainActor
    private func assertLibraryCollectionRowValue(
        of row: XCUIElement,
        is expected: String,
        named name: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        assertExists(row, named: name, file: file, line: line)
        XCTAssertTrue(
            waitUntil { (row.value as? String ?? "") == expected },
            "\(name) should read \"\(expected)\", got \"\(row.value as? String ?? "nil")\"",
            file: file,
            line: line
        )
    }

    /// A saved note's text is the button that opens its editor.
    @MainActor
    private func privateNote(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons[text].firstMatch
    }

    @MainActor
    private func setPrivateNoteButtons(
        _ isEnabled: Bool,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        openSettingsScreen("Playback", expecting: "Playback", in: app, file: file, line: line)
        let toggle = app.switches["playback-private-notes-toggle"]
        // Below the Speed and Voice Boost sections on a phone.
        scrollUntilExists(toggle, in: app, file: file, line: line)
        assertExists(toggle, named: "Private Notes toggle", file: file, line: line)
        scrollClearOfMiniPlayer(toggle, in: app)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        // The switch reports its new value once its binding updates, not in
        // the tap's instant, so wait for it (3 s, far past one main-actor
        // turn) before asserting; never tap again, which would toggle it back.
        let expected = isEnabled ? "1" : "0"
        _ = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: toggle)],
            timeout: 3
        )
        XCTAssertEqual(toggle.value as? String, expected, file: file, line: line)
    }

    /// While something plays, the mini player can sit over an element and
    /// still leave it hittable, so a tap would open Now Playing instead.
    @MainActor
    private func scrollClearOfMiniPlayer(_ element: XCUIElement, in app: XCUIApplication) {
        let miniPlayer = app.buttons["Open Now Playing"].firstMatch
        if !element.isHittable || (miniPlayer.exists && element.frame.maxY > miniPlayer.frame.minY) {
            app.swipeUp()
        }
    }

    /// Opens Now Playing's More menu once the card has finished expanding
    /// (the menu sits in the expanded card's bottom toolbar).
    @MainActor
    private func openNowPlayingMoreMenu(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let more = app.buttons["More Actions"].firstMatch
        let windowHeight = app.windows.firstMatch.frame.height
        let expandedMenu = NSPredicate { _, _ in more.isHittable && more.frame.minY > windowHeight / 2 }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expandedMenu, object: more)], timeout: 5),
            .completed,
            "More Actions should settle in the expanded card's bottom toolbar",
            file: file,
            line: line
        )
        more.tap()
        assertExists(app.buttons["Stop Playback"], named: "Now Playing More menu", file: file, line: line)
    }

    /// Opens the notes sheet from Now Playing's More menu; the Playback note
    /// setting must be on, since it also lists the note actions there.
    @MainActor
    private func openPrivateNotesSheet(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        openNowPlayingMoreMenu(in: app, file: file, line: line)
        let menuNotes = app.buttons["Menu Private Notes"]
        assertExists(menuNotes, named: "Private Notes menu action", file: file, line: line)
        menuNotes.tap()
        assertScreen("Private Notes", named: "Private Notes sheet", in: app, file: file, line: line)
    }

    /// Add Note lives in Now Playing's More menu.
    @MainActor
    private func addNoteFromMoreMenu(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        openNowPlayingMoreMenu(in: app, file: file, line: line)
        let add = app.buttons["Add Timestamped Note"].firstMatch
        assertHittable(add, named: "More menu Add Note", file: file, line: line)
        add.tap()
    }

    /// With the Playback note setting off, the More menu has neither Add
    /// Note nor Private Notes.
    @MainActor
    private func assertMoreMenuHidesPrivateNotes(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        openNowPlayingMoreMenu(in: app, file: file, line: line)
        XCTAssertFalse(
            app.buttons["Menu Private Notes"].exists,
            "Private Notes should leave the More menu while private notes are off",
            file: file,
            line: line
        )
        XCTAssertFalse(
            app.buttons["Add Timestamped Note"].exists,
            "Add Note should leave the More menu while private notes are off",
            file: file,
            line: line
        )
        // A tap outside the menu dismisses it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.08)).tap()
        XCTAssertTrue(
            app.buttons["Stop Playback"].waitForNonExistence(timeout: 5),
            "More menu should dismiss",
            file: file,
            line: line
        )
    }

    @MainActor
    func testSeededInboxEpisodeTapPlaysAndExpandsNowPlaying() throws {
        let app = makeSeededApp()
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        attachSmokeScreenshot(named: "inbox_episode_row_wide_artwork")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        attachSmokeScreenshot(named: "episode_tap_expanded_now_playing")

        openCurrentEpisodeDetailFromNowPlaying(in: app)
        edgeSwipeBack(in: app, untilVisible: seededEpisodeRow(in: app))
        let libraryTab = app.tabBars.buttons["Library"]
        assertExists(libraryTab, named: "Library tab after episode detail Back")
        XCTAssertTrue(libraryTab.isSelected)
        assertExists(seededEpisodeRow(in: app), named: "Inbox after episode detail Back")

        let miniPlayer = app.buttons["Open Now Playing"]
        assertExists(miniPlayer, named: "mini-player after episode detail Back")
        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)
        let podcastTitle = nowPlayingOverlay(in: app).buttons["Now Playing Podcast Title"].firstMatch
        assertHittable(podcastTitle, named: "Now Playing podcast title")
        podcastTitle.tap()
        assertExists(app.descendants(matching: .any)["Podcast Hero Header"], named: "show detail from Now Playing")
        assertExists(app.staticTexts["Episodes"], named: "show episodes section")

        tapBackButton(in: app)
        assertExists(libraryTab, named: "Library tab after show detail Back")
        XCTAssertTrue(libraryTab.isSelected)
        assertExists(seededEpisodeRow(in: app), named: "Inbox after show detail Back")
    }

    @MainActor
    func testSeededTapToPlayOffOpensEpisodeDetail() throws {
        let app = makeSeededApp()
        app.launch()

        openSettingsScreen("Playback", in: app)
        let tapToPlayToggle = app.switches["playback-tap-to-play-toggle"].firstMatch
        scrollUntilHittable(tapToPlayToggle, in: app)
        assertToggle(tapToPlayToggle, isOn: true)
        tapToggle(tapToPlayToggle, to: false)
        attachSmokeScreenshot(named: "settings_playback_tap_to_play_off")

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertHittable(inboxEpisode, named: "seeded inbox episode")
        attachSmokeScreenshot(named: "inbox_episode_row_tap_to_play_off")
        inboxEpisode.tap()

        assertExists(
            episodePlaybackControl(in: app),
            named: "episode detail after a row tap with Tap to Play off",
            timeout: 10
        )
        assertDoesNotExist(
            app.buttons["Open Now Playing"],
            named: "mini-player after a row tap with Tap to Play off",
            timeout: 2
        )

        tapBackButton(in: app)
        let playButton = app.buttons["episode-play-ui-test-episode-1"].firstMatch
        assertHittable(playButton, named: "Inbox row play button")
        playButton.tap()

        assertNowPlayingOverlay(in: app)
    }

    @MainActor
    func testSeededInboxEpisodeContextMenuPeekOpensEpisodeDetail() throws {
        let app = makeSeededApp()
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "inbox episode before Go to Show")
        inboxEpisode.press(forDuration: 1.2)
        let goToShow = app.buttons["Go to Show"]
        assertHittable(goToShow, named: "inbox Go to Show context action")
        goToShow.tap()
        assertExists(
            app.descendants(matching: .any)["Podcast Hero Header"],
            named: "show reached from the context action"
        )
        tapBackButton(in: app)

        openEpisodeDetailFromContextMenu(
            inboxEpisode,
            in: app,
            named: "inbox episode"
        )

        let showLink = app.buttons["UI Test Show"]
        assertHittable(showLink, named: "episode show link")
        showLink.tap()
        assertExists(app.descendants(matching: .any)["Podcast Hero Header"], named: "show detail")
    }

    @MainActor
    func testSeededInboxEpisodeOffersPlayedSwipeAction() throws {
        let app = makeSeededApp()
        app.launch()

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertHittable(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.swipeRight()

        assertHittable(app.buttons["Mark Played"], named: "Inbox Mark Played swipe action")
    }

    @MainActor
    func testSeededPodcastEpisodeContextMenuPeekOpensEpisodeDetail() throws {
        let app = makeSeededApp()
        app.launch()

        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()

        let podcastEpisode = seededEpisodeRow(in: app)
        openEpisodeDetailFromContextMenu(
            podcastEpisode,
            in: app,
            named: "podcast episode",
            expectsGoToShow: false
        )
    }

    @MainActor
    func testSeededInboxRendersLocalArtworkPreviewOnFirstScreenshot() throws {
        let app = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true,
            seedsArtworkPreview: true,
            artworkVariant: "placeholder"
        )
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode with preview")
        let firstRowScreenshot = inboxEpisode.screenshot()
        let attachment = XCTAttachment(screenshot: firstRowScreenshot)
        attachment.name = "inbox_first_paint_artwork_preview_row"
        attachment.lifetime = .keepAlways
        add(attachment)

        let pixelSummary = try artworkPreviewPixelSummary(from: firstRowScreenshot)
        XCTAssertGreaterThan(pixelSummary.previewPixels, 100)
        XCTAssertGreaterThan(pixelSummary.previewPixels, pixelSummary.placeholderPixels * 8)
        attachSmokeScreenshot(named: "inbox_first_paint_artwork_preview")
    }

    @MainActor
    func testSeededInboxRendersManyVariedLocalArtworkPreviews() throws {
        let app = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true,
            seedsArtworkPreview: true,
            seedsVariedArtworkPreviews: true,
            extraFeedCount: 80,
            artworkVariant: "placeholder"
        )
        app.launch()

        assertSectionItemExists("Library", named: "Library tab", in: app)
        waitForExternalTraceIfRequested(environmentKey: Self.manyArtworkTraceArmingSecondsEnvironmentKey)
        openAllPlaylist(in: app)

        let firstRow = seededEpisodeRow(in: app)
        assertExists(firstRow, named: "first seeded inbox episode with varied preview")
        let firstPixelSummary = try dominantArtworkPreviewPixelSummary(for: firstRow)
        XCTAssertGreaterThan(firstPixelSummary.previewPixels, firstPixelSummary.placeholderPixels * 8)

        let deeperRow = seededExtraEpisodeRow(in: app, index: 24)
        scrollUntilVisible(deeperRow, in: app, maxSwipes: 10)
        let deeperPixelSummary = try dominantArtworkPreviewPixelSummary(for: app)
        XCTAssertGreaterThan(deeperPixelSummary.previewPixels, deeperPixelSummary.placeholderPixels * 8)
        attachSmokeScreenshot(named: "inbox_many_varied_artwork_previews")
    }

    @MainActor
    func testOptInSeededManyArtworkPreviewInboxFirstPaintPerformance() throws {
        try requireManyArtworkPerformanceProbe()

        measureSeededInboxFirstPaintPerformance(
            seedsArtworkPreview: true,
            seedsVariedArtworkPreviews: true
        )
    }

    @MainActor
    func testOptInSeededManyPlaceholderInboxFirstPaintPerformance() throws {
        try requireManyArtworkPerformanceProbe()

        measureSeededInboxFirstPaintPerformance(
            seedsArtworkPreview: false,
            seedsVariedArtworkPreviews: false
        )
    }

    @MainActor
    private func measureSeededInboxFirstPaintPerformance(
        seedsArtworkPreview: Bool,
        seedsVariedArtworkPreviews: Bool
    ) {
        let app = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true,
            seedsArtworkPreview: seedsArtworkPreview,
            seedsVariedArtworkPreviews: seedsVariedArtworkPreviews,
            extraFeedCount: 80,
            artworkVariant: "placeholder"
        )
        let options = XCTMeasureOptions()
        options.iterationCount = 3

        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            app.launch()
            XCTAssertTrue(app.tabBars.buttons["Library"].existsOrWait(timeout: 5))
            openAllPlaylist(in: app)
            XCTAssertTrue(seededEpisodeRow(in: app).existsOrWait(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func testSeededMiniPlayerSwitchTabsAndExpands() throws {
        let app = makeSeededApp(forcesDarkMode: false, forcesLightMode: true)
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        dismissNowPlayingOverlay(in: app)

        let miniPlayer = app.buttons["Open Now Playing"]
        assertExists(miniPlayer, named: "mini-player after opening episode")

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(miniPlayer.existsOrWait(timeout: 5))
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(miniPlayer.existsOrWait(timeout: 5))
        openAllPlaylist(in: app)
        XCTAssertTrue(miniPlayer.existsOrWait(timeout: 5))

        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control")
    }

    @MainActor
    func testSeededCompletionRemovesCollapsedMiniPlayer() throws {
        let app = makeSeededApp(audioDurationSeconds: 15)
        app.launch()

        openSeededNowPlaying(in: app)
        dismissNowPlayingOverlay(in: app)

        let miniPlayer = app.buttons["Open Now Playing"]
        XCTAssertTrue(
            miniPlayer.absentOrWait(timeout: 25),
            "Natural completion should remove the collapsed mini-player."
        )
        let overlay = nowPlayingOverlay(in: app)
        XCTAssertTrue(overlay.absentOrWait(timeout: 5))
        assertDoesNotExist(
            finishedPlayback(in: overlay),
            named: "Finished presentation inside collapsed overlay"
        )
        assertDoesNotExist(
            finishedPlayback(in: app),
            named: "app-scoped collapsed Finished presentation"
        )
    }

    @MainActor
    func testSeededSleepTimerSheetMarksActiveChoiceAndExtends() throws {
        let app = makeSeededApp()
        app.launch()

        openSeededNowPlaying(in: app)

        let audioButton = app.buttons["Audio"]
        assertHittable(audioButton, named: "Audio control")
        audioButton.tap()
        let sleepTimerRow = app.buttons["audio-sleep-timer-row"]
        assertHittable(sleepTimerRow, named: "Sleep Timer row in the Audio sheet")
        sleepTimerRow.tap()

        let fifteenMinutes = app.buttons["15 Minutes"]
        assertHittable(fifteenMinutes, named: "15 Minutes sleep option")
        XCTAssertFalse(fifteenMinutes.isSelected, "No preset should be marked while the timer is off.")
        assertDoesNotExist(app.buttons["Add 15 Minutes"], named: "extend action while the timer is off")
        assertExists(app.buttons["Stop After This Episode"], named: "Stop After This Episode sleep option")
        fifteenMinutes.tap()
        assertElementValueNotEqual(sleepTimerRow, "Off", named: "armed Sleep Timer row")
        toolbarButton("Done", in: "Audio", of: app).tap()

        dismissNowPlayingOverlay(in: app)
        app.buttons["Open Now Playing"].tap()
        assertNowPlayingOverlay(in: app)
        assertValue(of: audioButton, contains: "sleep timer", named: "Audio control after reopening the player")

        audioButton.tap()
        assertElementValueNotEqual(sleepTimerRow, "Off", named: "Sleep Timer row after reopening the player")
        sleepTimerRow.tap()
        assertExists(fifteenMinutes, named: "15 Minutes sleep option after reopening the sheet")
        XCTAssertTrue(fifteenMinutes.isSelected, "The armed preset should be marked as selected.")
        let addFifteenMinutes = app.buttons["Add 15 Minutes"]
        assertHittable(addFifteenMinutes, named: "Add 15 Minutes action")
        addFifteenMinutes.tap()

        // Extending keeps the sheet open; the mode is now a non-preset
        // duration, so no preset row stays marked.
        let presetDeselected = NSPredicate { object, _ in
            (object as? XCUIElement)?.isSelected == false
        }
        wait(for: [expectation(for: presetDeselected, evaluatedWith: fifteenMinutes)], timeout: 5)
        assertExists(addFifteenMinutes, named: "Add 15 Minutes action after extending")
    }

    @MainActor
    func testSeededSleepTimerPresetsEditInSettingsAndSheet() throws {
        let app = makeSeededApp()
        app.launch()
        openSettings(in: app)
        app.buttons["Playback"].tap()
        let presetsRow = app.buttons["playback-sleep-timer-presets-row"]
        scrollUntilHittable(presetsRow, in: app)
        assertHittable(presetsRow, named: "Sleep Timer Presets row")
        presetsRow.tap()
        let firstPreset = app.buttons["sleep-timer-preset-1"]
        assertHittable(firstPreset, named: "first sleep timer preset picker")
        firstPreset.tap()
        let twentyMinutesChoice = app.buttons["20 Minutes"]
        assertHittable(twentyMinutesChoice, named: "20 Minutes preset choice")
        twentyMinutesChoice.tap()

        openSeededNowPlaying(in: app)
        app.buttons["Audio"].tap()
        let sleepTimerRow = app.buttons["audio-sleep-timer-row"]
        assertHittable(sleepTimerRow, named: "Sleep Timer row in the Audio sheet")
        sleepTimerRow.tap()
        let twentyMinutes = app.buttons["20 Minutes"]
        assertHittable(twentyMinutes, named: "edited 20 Minutes sleep option")
        assertDoesNotExist(app.buttons["5 Minutes"], named: "replaced 5 Minutes sleep option")

        let editPresets = app.buttons["Edit Presets"]
        assertHittable(editPresets, named: "Edit Presets button")
        editPresets.tap()
        assertExists(app.buttons["sleep-timer-preset-1"], named: "preset editor pushed inside the sheet")
        app.navigationBars["Sleep Timer"].buttons.firstMatch.tap()

        assertHittable(twentyMinutes, named: "20 Minutes sleep option after editing")
        twentyMinutes.tap()
        assertElementValueNotEqual(sleepTimerRow, "Off", named: "armed Sleep Timer row")
    }

    @MainActor
    func testSeededStopPlaybackFromMoreMenuRemovesCardAndMiniPlayer() throws {
        let app = makeSeededApp()
        app.launch()

        openSeededNowPlaying(in: app)

        app.buttons["More Actions"].tap()
        let stopPlayback = app.buttons["Stop Playback"]
        assertHittable(stopPlayback, named: "Stop Playback action")
        stopPlayback.tap()

        XCTAssertTrue(
            nowPlayingOverlay(in: app).absentOrWait(timeout: 5),
            "Stop Playback should collapse the Now Playing card."
        )
        XCTAssertTrue(
            app.buttons["Open Now Playing"].absentOrWait(timeout: 5),
            "Stop Playback should unload the episode and remove the mini-player."
        )
        assertDoesNotExist(
            finishedPlayback(in: app),
            named: "Finished presentation after stopping playback"
        )
    }

    @MainActor
    func testSeededExpandedCompletionReplaysAndDismissesWithoutMiniPlayer() throws {
        let app = makeSeededApp(audioDurationSeconds: 15)
        app.launch()

        openSeededNowPlaying(in: app)
        let overlay = nowPlayingOverlay(in: app)
        let finished = finishedPlayback(in: overlay)
        assertExists(finished, named: "expanded Finished state", timeout: 25)
        XCTAssertEqual(finished.label, "Finished")
        let replay = overlay.buttons["Replay"]
        let done = overlay.buttons["Done"]
        assertExists(replay, named: "Replay action")
        assertExists(done, named: "Done action")
        XCTAssertGreaterThanOrEqual(replay.frame.width, 44)
        XCTAssertGreaterThanOrEqual(replay.frame.height, 44)
        XCTAssertGreaterThanOrEqual(done.frame.width, 44)
        XCTAssertGreaterThanOrEqual(done.frame.height, 44)
        assertDoesNotExist(playbackProgress(in: app), named: "progress control after completion")
        assertDoesNotExist(overlay.buttons["Up Next"], named: "Up Next control after completion")
        assertDoesNotExist(app.buttons["Open Now Playing"], named: "mini-player behind Finished state")

        replay.tap()
        XCTAssertTrue(
            finished.absentOrWait(timeout: 5),
            "Replay should return the overlay to live Now Playing."
        )
        assertExists(playbackProgress(in: app), named: "progress control after Replay")
        assertExists(finished, named: "Finished state after Replay completes", timeout: 25)
        assertDoesNotExist(app.buttons["Open Now Playing"], named: "mini-player after second completion")

        done.tap()
        XCTAssertTrue(
            overlay.absentOrWait(timeout: 5),
            "Done should finish the existing card dismissal before unmounting the overlay."
        )
        assertDoesNotExist(app.buttons["Open Now Playing"], named: "mini-player after Done")
    }

    @MainActor
    func testSeededCompletionDuringCancelledDismissDragReturnsFinishedCard() throws {
        let app = makeSeededApp(audioDurationSeconds: 8)
        app.launchArguments.append("--opencast-frame-probe")
        app.launch()

        openSeededNowPlaying(in: app)
        let overlay = nowPlayingOverlay(in: app)
        holdNowPlayingDismissDrag(in: app, travelling: 0.08, holdDuration: 10)

        // The 8 s episode completes during the 10 s hold; the system's
        // interactive dismissal reports no drag marks to order against.
        let finished = finishedPlayback(in: overlay)
        assertHittable(finished, named: "Finished card after cancelled completion drag", timeout: 5)
        assertHittable(overlay.buttons["Replay"], named: "Replay after cancelled completion drag")

        overlay.buttons["Done"].tap()
        XCTAssertTrue(overlay.absentOrWait(timeout: 5))
    }

    @MainActor
    func testSeededCompletionDuringDismissDragCompletesDismissal() throws {
        let app = makeSeededApp(audioDurationSeconds: 8)
        app.launchArguments.append("--opencast-frame-probe")
        app.launch()

        openSeededNowPlaying(in: app)
        let overlay = nowPlayingOverlay(in: app)
        holdNowPlayingDismissDrag(in: app, travelling: 0.34, holdDuration: 10)

        XCTAssertTrue(
            overlay.absentOrWait(timeout: 5),
            "A completion drag above threshold should finish dismissal."
        )
        assertDoesNotExist(finishedPlayback(in: app), named: "Finished card after completed dismissal")
        assertHittable(sectionItem("Library", in: app), named: "interactive Library tab after completion dismissal")
        let summary = captureFramePacingSummary(
            in: app,
            expectedSessions: 1,
            containing: "card-dismissed"
        )
        assertEventOrder(
            ["playback-finished", "card-dismissed"],
            in: summary,
            named: "completion during held dismiss drag that dismisses"
        )
    }

    @MainActor
    func testSeededNearEndCompletionDuringEntranceShowsFinishedCard() throws {
        let app = makeSeededApp(
            audioDurationSeconds: 15,
            skipIntroSeconds: 14.4
        )
        app.launch()

        openSeededNowPlaying(in: app)
        let overlay = nowPlayingOverlay(in: app)
        let finished = finishedPlayback(in: overlay)
        assertHittable(finished, named: "Finished card after near-end entrance", timeout: 5)
        assertHittable(overlay.buttons["Replay"], named: "Replay after near-end entrance")
    }

    @MainActor
    func testSeededMiniPlayerTabAccessorySurvivesInboxScrollAndExpands() throws {
        let app = makeSeededApp(extraFeedCount: 12)
        app.launch()

        assertSectionItemExists("Library", named: "Library tab", in: app)
        enableTabBarMinimizeOnScroll(in: app)
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        dismissNowPlayingOverlay(in: app)

        let miniPlayer = app.buttons["Open Now Playing"]
        let tabBar = app.tabBars.firstMatch
        assertExists(miniPlayer, named: "mini-player before Inbox scroll")
        assertExists(tabBar, named: "tab bar before Inbox scroll")
        XCTAssertTrue(miniPlayer.isHittable)
        let expanded = app.descendants(matching: .any)["mini-player-expanded"].firstMatch
        assertExists(expanded, named: "expanded player placement")
        attachSmokeScreenshot(named: "mini_player_tab_accessory_expanded")

        scrollUntilExists(seededExtraEpisodeRow(in: app, index: 8), in: app, maxSwipes: 4)

        assertExists(miniPlayer, named: "mini-player after Inbox scroll")
        assertExists(tabBar, named: "tab bar after Inbox scroll")
        XCTAssertTrue(miniPlayer.isHittable)
        let inline = app.descendants(matching: .any)["mini-player-inline"].firstMatch
        assertExists(inline, named: "inline player placement after scrolling")
        attachSmokeScreenshot(named: "mini_player_tab_accessory_inbox_scrolled")

        scrollBackUpUntilExists(expanded, in: app, named: "expanded player restored on upward scroll")

        openSection("Search", in: app)
        assertExists(app.searchFields.firstMatch, named: "Search tab search field")
        openAllPlaylist(in: app)
        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control")
    }

    @MainActor
    func testOptInSeededLongShowNotesColdStartInboxEpisodeTapPlaysAndExpandsNowPlaying() throws {
        try requireLongShowNotesColdStartProbe()
        let app = makeSeededApp(seedsLongShowNotes: true, extraFeedCount: 8)
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        waitForExternalTraceIfRequested(environmentKey: Self.coldStartTraceArmingSecondsEnvironmentKey)
        let tapStartedAt = Date.now
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        let tapToNowPlaying = Date.now.timeIntervalSince(tapStartedAt)
        XCTContext.runActivity(
            named: String(format: "Long show notes tap to Now Playing %.3fs", tapToNowPlaying)
        ) { _ in }
        assertExists(playbackProgress(in: app), named: "Playback Progress control")
    }

    @MainActor
    func testSeededEpisodeTapWhileListeningPlaysAndExpandsNowPlaying() throws {
        let app = makeSeededApp()
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        dismissNowPlayingOverlay(in: app)

        assertExists(inboxEpisode, named: "seeded inbox episode after returning to Inbox")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control after second episode tap")
        attachSmokeScreenshot(named: "episode_tap_while_listening_expanded_now_playing")
    }

    @MainActor
    func testSeededPlayEpisodeButtonWhileListeningExpandsNowPlaying() throws {
        let app = makeSeededApp(seedsEpisodeProgress: true)
        app.launch()

        assertSectionItemExists("Library", named: "Library tab", in: app)
        let miniPlayer = app.buttons["Open Now Playing"]
        assertExists(miniPlayer, named: "restored mini-player")
        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)

        let playButton = nowPlayingOverlay(in: app).buttons["Play"].firstMatch
        assertExists(playButton, named: "restored playback play button")
        playButton.tap()
        dismissNowPlayingOverlay(in: app)

        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()

        let completedEpisode = seededCompletedEpisodeRow(in: app)
        scrollUntilExists(completedEpisode, in: app)
        assertExists(completedEpisode, named: "completed podcast episode row")
        openEpisodeDetailFromContextMenu(
            completedEpisode,
            in: app,
            named: "completed podcast episode",
            expectsGoToShow: false
        )

        let playEpisodeButton = app.buttons["Play Episode"]
        assertExists(playEpisodeButton, named: "Play Episode button while another episode is playing")
        waitForExternalTraceIfRequested(environmentKey: Self.playEpisodeTraceArmingSecondsEnvironmentKey)
        playEpisodeButton.tap()

        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control after Play Episode")
    }

    @MainActor
    func testNowPlayingFramePacing() throws {
        let app = makeSeededApp(seedsEpisodeProgress: true)
        // Enable the probe via a launch argument: xctestrun EnvironmentVariables
        // do not reach the cloned UI-test runner's ProcessInfo, but launch
        // arguments set here always reach the app under test.
        app.launchArguments.append("--opencast-frame-probe")
        app.launch()

        // Session 1: expand Now Playing from the restored mini-player.
        let miniPlayer = app.buttons["Open Now Playing"]
        assertExists(miniPlayer, named: "restored mini-player")
        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)
        let playButton = nowPlayingOverlay(in: app).buttons["Play"].firstMatch
        assertExists(playButton, named: "restored playback play button")
        playButton.tap()
        dismissNowPlayingOverlay(in: app)

        // Session 2: blue Play Episode button while another episode is playing.
        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()
        let completedEpisode = seededCompletedEpisodeRow(in: app)
        scrollUntilExists(completedEpisode, in: app)
        assertExists(completedEpisode, named: "completed podcast episode row")
        openEpisodeDetailFromContextMenu(
            completedEpisode,
            in: app,
            named: "completed podcast episode",
            expectsGoToShow: false
        )
        let playEpisodeButton = app.buttons["Play Episode"]
        assertExists(playEpisodeButton, named: "Play Episode button while another episode is playing")
        let sessionsBefore = frameSummaryValue(in: app).components(separatedBy: "session=").count - 1
        playEpisodeButton.tap()
        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control after Play Episode")

        let summary = captureFramePacingSummary(in: app, expectedSessions: sessionsBefore + 1, containing: "card-settled")
        let newSessions = summary.components(separatedBy: " || ").filter { $0.contains("session=") }.dropFirst(sessionsBefore)
        XCTAssertTrue(newSessions.contains { $0.contains("card-settled") }, "expected a new settled presentation: \(summary)")
    }

    @MainActor
    func testSeededEpisodeProgressRestoresMiniPlayerAndShowsRows() throws {
        let app = makeSeededApp(seedsEpisodeProgress: true)
        app.launch()

        assertSectionItemExists("Library", named: "Library tab", in: app)
        assertExists(app.buttons["Open Now Playing"], named: "restored mini-player")

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded in-progress inbox episode")
        assertExists(app.staticTexts["2m left"], named: "remaining time row label")
        attachSmokeScreenshot(named: "inbox_episode_progress")

        openSection("Library", in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()

        let completedEpisode = seededCompletedEpisodeRow(in: app)
        scrollUntilExists(completedEpisode, in: app)
        assertExists(completedEpisode, named: "completed podcast episode row")
        XCTAssertTrue((completedEpisode.value as? String)?.contains("Completed") == true)
        attachSmokeScreenshot(named: "podcast_detail_episode_progress")

        app.buttons["Open Now Playing"].tap()
        assertNowPlayingOverlay(in: app)
        assertExists(nowPlayingOverlay(in: app).buttons["Play"].firstMatch, named: "restored paused playback control")
    }

    @MainActor
    func testSeededLibraryPodcastCanSwipeRemove() throws {
        let app = makeSeededApp()
        app.launch()

        openLibrary(in: app)
        let podcastRow = seededSubscriptionRow(in: app)
        assertExists(podcastRow, named: "seeded library podcast row")

        podcastRow.swipeLeft()
        let removeButton = app.buttons["Remove Podcast Swipe Action"]
        assertExists(removeButton, named: "Unsubscribe swipe action")
        attachSmokeScreenshot(named: "library_swipe_remove")
        removeButton.tap()

        let confirmButton = unsubscribeConfirmationButton(in: app)
        assertExists(confirmButton, named: "Unsubscribe confirmation action")
        attachSmokeScreenshot(named: "library_remove_confirmation")
        confirmButton.tap()

        XCTAssertTrue(podcastRow.absentOrWait(timeout: 5))
        assertExists(app.staticTexts["No Subscriptions"], named: "empty library after removal")
        let libraryAddPodcastButton = app.buttons["Library Empty Add Podcast"]
        let librarySampleButton = app.buttons["Library Empty Try This American Life"]
        assertExists(libraryAddPodcastButton, named: "empty library Add Podcast action")
        assertExists(librarySampleButton, named: "empty library sample action")
        XCTAssertLessThan(libraryAddPodcastButton.frame.height, 80)
        XCTAssertLessThan(librarySampleButton.frame.height, 80)
        XCTAssertGreaterThan(libraryAddPodcastButton.frame.width, 180)
        XCTAssertGreaterThan(librarySampleButton.frame.width, 180)
        XCTAssertLessThan(abs(libraryAddPodcastButton.frame.midX - app.staticTexts["No Subscriptions"].frame.midX), 4)
        XCTAssertLessThan(abs(librarySampleButton.frame.midX - app.staticTexts["No Subscriptions"].frame.midX), 4)
        attachSmokeScreenshot(named: "library_after_swipe_remove")

        // The removed show's episodes leave the All playlist with it.
        openAllPlaylist(in: app)
        assertExists(app.staticTexts["No Matching Episodes"], named: "empty All playlist after removal")
        attachSmokeScreenshot(named: "all_playlist_after_library_swipe_remove")
    }

    @MainActor
    func testSeededCompactLibraryGridSortAndNewEpisodeBadges() throws {
        // On iOS 27.2 the View Options menus keep the app from idling, so XCUITest waits
        // up to 60 s before taps; a slow runner overruns the default 180 s.
        executionTimeAllowance = 600
        let app = makeSeededApp(
            seedsArtworkPreview: true,
            seedsVariedArtworkPreviews: true,
            seedsLibraryNewEpisodes: true,
            artworkVariant: "placeholder"
        )
        app.launch()

        openLibrary(in: app)
        let list = libraryContainer("Library List", in: app)
        let grid = libraryContainer("Library Grid", in: app)
        let aardvark = libraryShow(Self.aardvarkSubscriptionRowIdentifier, in: app)
        let mainShow = libraryShow(Self.seededSubscriptionRowIdentifier, in: app)
        let zephyr = libraryShow(Self.zephyrSubscriptionRowIdentifier, in: app)

        // Automatic resolves to the list at compact width.
        assertExists(list, named: "Library list under Automatic")
        assertDoesNotExist(grid, named: "Library grid under Automatic")
        assertSeededNewEpisodeValues(aardvark: aardvark, mainShow: mainShow, zephyr: zephyr)
        attachSmokeScreenshot(named: "library_compact_list_badges")

        chooseLibraryViewOption("Grid", in: app)
        assertExists(grid, named: "Library grid after choosing Grid")
        assertDoesNotExist(list, named: "Library list after choosing Grid", timeout: 5)
        assertSeededNewEpisodeValues(aardvark: aardvark, mainShow: mainShow, zephyr: zephyr)
        XCTAssertTrue(
            waitUntil { libraryTilesShareRow([aardvark, mainShow, zephyr], in: app) },
            "Three grid tiles should share one on-screen row in title order"
        )
        attachSmokeScreenshot(named: "library_compact_grid")

        chooseLibraryViewOption("Recent Episodes", inSubmenu: "Sort By", in: app)
        XCTAssertTrue(
            waitUntil { libraryTilesShareRow([zephyr, mainShow, aardvark], in: app) },
            "Recent Episodes should order grid tiles newest release first"
        )
        attachSmokeScreenshot(named: "library_compact_grid_recent")

        // Compact tiles are too narrow for a swipe action; removal stays
        // reachable from the context menu.
        aardvark.press(forDuration: 1.2)
        let removeAction = app.buttons["Unsubscribe"].firstMatch
        assertHittable(removeAction, named: "compact grid tile Unsubscribe context action")
        dismissContextualMenu(in: app)
        assertDoesNotExist(removeAction, named: "dismissed grid tile context menu", timeout: 5)

        mainShow.tap()
        assertExists(
            app.descendants(matching: .any)["Podcast Hero Header"],
            named: "podcast detail opened from a grid tile"
        )
        tapBackButton(in: app)
        assertExists(grid, named: "Library grid after podcast detail Back")

        chooseLibraryViewOption("List", in: app)
        assertExists(list, named: "Library list after choosing List")
        assertDoesNotExist(grid, named: "Library grid after choosing List", timeout: 5)
        // From the grid, so only a stored Automatic can bring the list back.
        chooseLibraryViewOption("Grid", in: app)
        assertExists(grid, named: "Library grid before choosing Automatic")
        assertDoesNotExist(list, named: "Library list before choosing Automatic", timeout: 5)
        chooseLibraryViewOption("Automatic", in: app)
        assertExists(list, named: "Library list after choosing Automatic at compact width")
        assertDoesNotExist(grid, named: "Library grid after choosing Automatic at compact width")

        openSettingsScreen("Look & Feel", in: app)
        let badgesToggle = app.switches.matching(
            NSPredicate(format: "label CONTAINS %@", "New Episode Badges")
        ).firstMatch
        assertExists(badgesToggle, named: "New Episode Badges toggle")
        scrollUntilHittable(badgesToggle, in: app, maxSwipes: 3)
        assertToggle(badgesToggle, isOn: true)
        let minimizeTabBarToggle = app.switches.matching(
            NSPredicate(format: "label CONTAINS %@", "Minimize Tab Bar on Scroll")
        ).firstMatch
        assertExists(minimizeTabBarToggle, named: "Minimize Tab Bar on Scroll toggle")
        assertToggle(minimizeTabBarToggle, isOn: false)
        tapToggle(badgesToggle, to: false)

        openLibrary(in: app)
        assertNewEpisodeValue(of: mainShow, is: "", named: "UI Test Show row with badges off")
        assertNewEpisodeValue(of: zephyr, is: "", named: "Zephyr row with badges off")
        attachSmokeScreenshot(named: "library_compact_list_badges_hidden")

        openSettingsScreen("Look & Feel", in: app)
        assertHittable(badgesToggle, named: "New Episode Badges toggle after returning to Look & Feel")
        tapToggle(badgesToggle, to: true)
        openLibrary(in: app)
        assertNewEpisodeValue(of: mainShow, is: "3 new episodes", named: "UI Test Show row with badges back on")
    }

    /// Every feed fails the way it does on a device with no network. The
    /// pull must leave each row's status as it was and raise one offline
    /// notice on the Library and the podcast page.
    @MainActor
    func testSeededOfflineRefreshShowsNoticeWithoutFlaggingFeeds() throws {
        let app = makeSeededApp(seedsLibraryNewEpisodes: true)
        app.launchEnvironment["OPENCAST_UI_TEST_FEED_TRANSPORT_FAILURE"] = "notConnectedToInternet"
        app.launch()

        openLibrary(in: app)
        let list = libraryContainer("Library List", in: app)
        assertExists(list, named: "Library list before the offline refresh")
        let mainShow = libraryShow(Self.seededSubscriptionRowIdentifier, in: app)
        let shows = [
            libraryShow(Self.aardvarkSubscriptionRowIdentifier, in: app),
            mainShow,
            libraryShow(Self.zephyrSubscriptionRowIdentifier, in: app)
        ]
        for show in shows {
            assertExists(show, named: "seeded Library row before the offline refresh")
        }
        assertNoFeedProblems(in: app, named: "seeded Library rows before the offline refresh")
        let notice = app.descendants(matching: .any)["Library Offline Notice"]
        assertDoesNotExist(notice, named: "offline notice before any refresh")

        pullToRefresh(list)
        let libraryNoticeAppeared = notice.existsOrWait(timeout: 60)
        assertNoRefreshInFlight(in: app)
        attachSmokeScreenshot(named: "offline_refresh_library")
        XCTAssertTrue(libraryNoticeAppeared, "Library Offline Notice should appear after an offline pull to refresh")
        assertNoFeedProblems(in: app, named: "seeded Library rows after the offline refresh")

        openLibrary(in: app)
        mainShow.tap()
        let hero = app.descendants(matching: .any).matching(identifier: "Podcast Hero Header")
        assertExists(hero.firstMatch, named: "podcast hero after the offline refresh")
        // The hero header's identifier replaces its children's, so the
        // notice is found by its copy among the hero's elements.
        assertExists(
            hero.descendants(matching: .staticText)
                .matching(NSPredicate(format: "label BEGINSWITH %@", "Offline — feeds will refresh"))
                .firstMatch,
            named: "offline notice under the podcast hero header",
            timeout: 60
        )
        assertNoFeedProblems(in: app, named: "podcast page after the offline refresh")
        attachSmokeScreenshot(named: "offline_refresh_podcast_page")
    }

    /// Loads a stored Grid choice (compact width would otherwise default to
    /// the list) and checks the column rule against real frames: the largest
    /// text drops the phone grid to two columns. The iPhone app is
    /// portrait-only, so the three-column landscape cap lives in
    /// `LibraryGridMetricsTests` alone.
    @MainActor
    func testSeededCompactLibraryLoadsStoredGridAtLargestText() throws {
        let app = makeSeededApp(
            seedsArtworkPreview: true,
            seedsVariedArtworkPreviews: true,
            seedsLibraryNewEpisodes: true,
            seededLibraryLayout: "grid",
            extraFeedCount: 1,
            artworkVariant: "placeholder",
            preferredContentSizeCategoryName: "UICTContentSizeCategoryAccessibilityXXXL"
        )
        app.launch()

        openLibrary(in: app)
        assertExists(libraryContainer("Library Grid", in: app), named: "stored Library grid")
        assertDoesNotExist(libraryContainer("Library List", in: app), named: "Library list under a stored Grid")

        // Title order: Aardvark, UI Test Extra Show 1, UI Test Show, Zephyr.
        let aardvark = libraryShow(Self.aardvarkSubscriptionRowIdentifier, in: app)
        let extraShow = libraryShow(Self.firstExtraSubscriptionRowIdentifier, in: app)
        let mainShow = libraryShow(Self.seededSubscriptionRowIdentifier, in: app)
        let zephyr = libraryShow(Self.zephyrSubscriptionRowIdentifier, in: app)

        XCTAssertTrue(
            waitUntil { libraryTilesShareRow([aardvark, extraShow], in: app) },
            "The first two tiles should share a row at the largest text size"
        )
        XCTAssertTrue(
            waitUntil { libraryTilesShareRow([mainShow, zephyr], in: app) },
            "The last two tiles should share the second row at the largest text size"
        )
        XCTAssertGreaterThan(
            mainShow.frame.minY,
            aardvark.frame.midY,
            "The third tile should wrap to a second row at the largest text size"
        )
        attachSmokeScreenshot(named: "library_compact_grid_largest_text")
    }

    @MainActor
    func testSeededPodcastPullDownOpensSearch() throws {
        let app = makeSeededApp()
        app.launch()

        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()

        let hero = app.descendants(matching: .any)["Podcast Hero Header"]
        assertExists(hero, named: "podcast hero before pull-down search")
        assertDoesNotExist(app.searchFields.firstMatch, named: "podcast search field before pull-down")

        pullDownToSearch(in: app)

        let searchField = app.searchFields.firstMatch
        assertExists(searchField, named: "podcast search field after pull-down")
        XCTAssertTrue(hero.absentOrWait(timeout: 5), "podcast hero should hide when pull-down opens search")

        searchField.typeText("Deterministic UI Episode")
        let result = seededEpisodeRow(in: app)
        assertExists(result, named: "pull-down search result")
        // The list is still settling from the pull-down, and a row mid-move
        // has no hit point, so `isHittable` fails instead of returning false.
        XCTAssertTrue(waitForStableFrame(of: result), "The pull-down search result should settle")
        assertHittable(result, named: "pull-down search result without scrolling")

        let closeButton = app.buttons["Close"].firstMatch
        assertExists(closeButton, named: "podcast search close button after pull-down")
        closeButton.tap()
        assertExists(hero, named: "podcast hero after canceling pull-down search")
        assertDoesNotExist(app.searchFields.firstMatch, named: "podcast search field after canceling pull-down")
    }

    @MainActor
    func testSeededPodcastSearchKeepsResultsFrontAndCenter() throws {
        let app = makeSeededApp()
        app.launch()

        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()

        let hero = app.descendants(matching: .any)["Podcast Hero Header"]
        assertExists(hero, named: "podcast hero before search")
        assertDoesNotExist(app.searchFields.firstMatch, named: "inactive podcast search field")

        let actionsButton = app.buttons["Podcast Actions"]
        assertExists(actionsButton, named: "podcast actions menu")
        actionsButton.tap()
        app.buttons["Search"].firstMatch.tap()

        let searchField = app.searchFields.firstMatch
        assertExists(searchField, named: "podcast episode search field")
        XCTAssertTrue(hero.absentOrWait(timeout: 5))

        searchField.typeText("Deterministic UI Episode")
        let result = seededEpisodeRow(in: app)
        assertHittable(result, named: "podcast episode search result without scrolling")

        let closeButton = app.buttons["Close"].firstMatch
        assertExists(closeButton, named: "podcast search close button with query")
        closeButton.tap()
        assertExists(hero, named: "podcast hero after closing populated search")
        assertDoesNotExist(app.searchFields.firstMatch, named: "podcast search field after populated close")
        assertHittable(actionsButton, named: "podcast actions after closing populated search")

        actionsButton.tap()
        app.buttons["Search"].firstMatch.tap()

        let reopenedSearchField = app.searchFields.firstMatch
        assertExists(reopenedSearchField, named: "reopened podcast episode search field")
        reopenedSearchField.typeText("Deterministic")
        reopenedSearchField.tap()
        let clearButton = reopenedSearchField.buttons["Clear text"].firstMatch
        assertExists(clearButton, named: "podcast search clear button")
        clearButton.tap()
        assertDoesNotExist(hero, named: "podcast hero after clearing search")

        let clearedSearchCloseButton = app.buttons["Close"].firstMatch
        assertExists(clearedSearchCloseButton, named: "podcast search close button after clearing")
        clearedSearchCloseButton.tap()
        assertExists(hero, named: "podcast hero after canceling search")
        assertDoesNotExist(app.searchFields.firstMatch, named: "podcast search field after cleared close")
        assertExists(
            app.buttons["Sort Episodes, Newest First"],
            named: "podcast sort control after canceling search"
        )
        assertExists(
            app.buttons["Filter Episodes, All Episodes"],
            named: "podcast filter control after canceling search"
        )
    }

    @MainActor
    func testSeededPodcastAutoDetectToggleConfirmsAndEnables() throws {
        let app = makeSeededApp()
        app.launch()

        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()

        let actionsButton = app.buttons["Podcast Actions"]
        assertExists(actionsButton, named: "podcast actions menu")
        actionsButton.tap()

        let toggle = app.buttons["Automatically Detect Ads"]
        assertExists(toggle, named: "Automatically Detect Ads toggle")
        attachSmokeScreenshot(named: "podcast_actions_auto_detect_toggle")
        toggle.tap()

        // Enabling routes through the standing-opt-in confirmation with the
        // play-trigger contract copy; disabling below is immediate.
        let confirmButton = app.sheets.buttons["Turn On"].firstMatch
        assertExists(confirmButton, named: "auto-detect confirmation action")
        assertExists(
            elementContaining(label: "analyzed for ads when you play or download them", in: app),
            named: "auto-detect confirmation contract copy"
        )
        attachSmokeScreenshot(named: "podcast_auto_detect_confirmation")
        confirmButton.tap()

        actionsButton.tap()
        assertExists(toggle, named: "Automatically Detect Ads toggle after enabling")
        toggle.tap()
        assertDoesNotExist(app.sheets.firstMatch, named: "confirmation dialog after disabling")
    }

    @MainActor
    func testSeededPodcastPlaybackSkipSettingsValidateSaveAndReset() throws {
        // Podcast Actions is a long system menu; while it is open XCUITest can
        // wait its full 60 s for animations to idle before the next tap.
        executionTimeAllowance = 300
        let app = makeSeededApp()
        app.launch()

        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()

        openPodcastPlaybackSettings(in: app)
        let navigationBar = app.navigationBars["Playback Settings"]
        let introField = app.textFields["Skip Intro Duration"]
        let outroField = app.textFields["Skip Outro Duration"]
        assertExists(toolbarButton("Cancel", in: "Playback Settings", of: app), named: "playback settings cancel action")
        assertExists(toolbarButton("Save", in: "Playback Settings", of: app), named: "playback settings save action")
        assertExists(introField, named: "skip intro duration field")
        assertExists(outroField, named: "skip outro duration field")
        XCTAssertTrue(introField.label.contains("Skip Intro duration"))
        XCTAssertTrue(outroField.label.contains("Skip Outro duration"))
        XCTAssertEqual(introField.value as? String, "0:00")
        XCTAssertEqual(outroField.value as? String, "0:00")

        let introStepper = app.steppers["Adjust Skip Intro"]
        assertHittable(introStepper, named: "native skip intro stepper")
        let increaseIntro = introStepper.coordinate(
            withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)
        )
        let decreaseIntro = introStepper.coordinate(
            withNormalizedOffset: CGVector(dx: 0.80, dy: 0.5)
        )
        increaseIntro.tap()
        XCTAssertEqual(introField.value as? String, "0:05")
        decreaseIntro.tap()
        XCTAssertEqual(introField.value as? String, "0:00")

        replaceText(in: introField, with: "1:99", app: app)
        toolbarButton("Save", in: "Playback Settings", of: app).tap()
        assertExists(
            app.staticTexts["Podcast Playback Settings Error"],
            named: "invalid playback duration error"
        )

        replaceText(in: introField, with: "1:05", app: app)
        assertDoesNotExist(
            app.staticTexts["Podcast Playback Settings Error"],
            named: "stale validation error after editing"
        )
        replaceText(in: outroField, with: "0:30", app: app)
        XCTAssertEqual(introField.value as? String, "1:05")
        XCTAssertEqual(outroField.value as? String, "0:30")
        toolbarButton("Save", in: "Playback Settings", of: app).tap()
        assertDoesNotExist(navigationBar, named: "playback settings after save")

        openPodcastPlaybackSettings(in: app)
        let reopenedNavigationBar = app.navigationBars["Playback Settings"]
        let reopenedIntroField = app.textFields["Skip Intro Duration"]
        let reopenedOutroField = app.textFields["Skip Outro Duration"]
        assertExists(reopenedIntroField, named: "reopened skip intro duration field")
        XCTAssertEqual(reopenedIntroField.value as? String, "1:05")
        XCTAssertEqual(reopenedOutroField.value as? String, "0:30")

        let resetBoth = app.buttons["Reset Both"]
        assertHittable(resetBoth, named: "reset both playback skips")
        resetBoth.tap()
        XCTAssertEqual(reopenedIntroField.value as? String, "0:00")
        XCTAssertEqual(reopenedOutroField.value as? String, "0:00")
        toolbarButton("Save", in: "Playback Settings", of: app).tap()
        assertDoesNotExist(reopenedNavigationBar, named: "playback settings after reset save")

        openPodcastPlaybackSettings(in: app)
        XCTAssertEqual(app.textFields["Skip Intro Duration"].value as? String, "0:00")
        XCTAssertEqual(app.textFields["Skip Outro Duration"].value as? String, "0:00")
    }

    /// The seeded show has its own 1.5x. The Audio sheet's stepper sets the
    /// episode's own speed, which then wins over the show's new speed
    /// saved from the show's page, without a replay.
    @MainActor
    func testSeededPodcastCustomSpeedAppliesAndTogglesFromNowPlaying() throws {
        let app = makeSeededApp(audioDurationSeconds: 600, podcastPlaybackRate: 1.5)
        app.launch()

        openSeededNowPlaying(in: app)
        let speedButton = app.buttons["Audio"]
        assertHittable(speedButton, named: "Audio control")
        assertValue(of: speedButton, becomes: "1.5x", named: "Audio control at the show's own speed")

        speedButton.tap()
        let faster = audioSheetSpeedButton("Increment", in: app)
        assertHittable(faster, named: "faster speed step")
        faster.tap()
        faster.tap()
        assertValue(of: speedButton, becomes: "2.0x", named: "Audio control after two steps to 2.0x for the episode")
        XCTAssertFalse(faster.isEnabled, "2.0x is the fastest step")
        toolbarButton("Done", in: "Audio", of: app).tap()

        dismissNowPlayingOverlay(in: app)
        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()
        openPodcastPlaybackSettings(in: app)
        let customSpeed = app.switches["podcast-playback-settings-custom-speed-toggle"]
        assertExists(customSpeed, named: "Custom Speed toggle")
        assertToggle(customSpeed, isOn: true)
        // Now Playing's 2.0x was the episode's own; the show kept 1.5x.
        let speedPicker = app.buttons["podcast-playback-settings-speed-picker"]
        assertHittable(speedPicker, named: "show speed picker")
        speedPicker.tap()
        let oneTwentyFive = app.buttons["1.25x"].firstMatch
        assertHittable(oneTwentyFive, named: "1.25x speed choice")
        oneTwentyFive.tap()
        let navigationBar = app.navigationBars["Playback Settings"]
        toolbarButton("Save", in: "Playback Settings", of: app).tap()
        assertDoesNotExist(navigationBar, named: "playback settings after save")

        let miniPlayer = app.buttons["Open Now Playing"]
        assertHittable(miniPlayer, named: "mini-player after saving the show's speed")
        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)
        // The episode's own speed wins over the show's new one.
        assertValue(of: speedButton, becomes: "2.0x", named: "Audio control after saving 1.25x for the show")
    }

    @MainActor
    func testSeededAutoDetectPlayTriggerEnqueuesAutoPass() throws {
        let app = makeSeededApp(
            seedsCompletedTranscript: true,
            seedsCompletedAdAnalysis: true,
            seedsEpisodeProgress: true
        )
        app.launch()

        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()

        let actionsButton = app.buttons["Podcast Actions"]
        assertExists(actionsButton, named: "podcast actions menu")
        actionsButton.tap()
        let toggle = app.buttons["Automatically Detect Ads"]
        assertExists(toggle, named: "Automatically Detect Ads toggle")
        toggle.tap()
        let confirmButton = app.sheets.buttons["Turn On"].firstMatch
        assertExists(confirmButton, named: "auto-detect confirmation action")
        confirmButton.tap()

        // Playing the unanalyzed episode of the opted-in show enqueues an
        // auto pass; playing the analyzed one enqueues nothing. The queue's
        // run log in the app container is the proof artifact — this test is
        // the deterministic driver for it.
        let unanalyzedRow = seededCompletedEpisodeRow(in: app)
        scrollUntilExists(unanalyzedRow, in: app)
        assertExists(unanalyzedRow, named: "unanalyzed seeded episode row")
        unanalyzedRow.tap()
        assertNowPlayingOverlay(in: app)
        dismissNowPlayingOverlay(in: app)

        let analyzedRow = seededEpisodeRow(in: app)
        assertExists(analyzedRow, named: "analyzed seeded episode row")
        analyzedRow.tap()
        assertNowPlayingOverlay(in: app)
        dismissNowPlayingOverlay(in: app)
    }

    @MainActor
    func testDetectAdsFirstTapStartsOnDeviceDetection() throws {
        let app = makeSeededApp()
        app.launch()

        openAllPlaylist(in: app)
        let episodeRow = seededEpisodeRow(in: app)
        assertExists(episodeRow, named: "seeded inbox episode row")
        episodeRow.press(forDuration: 1.2)
        let detectAction = app.buttons["Detect Ads"].firstMatch
        assertExists(detectAction, named: "Detect Ads context action")
        detectAction.tap()

        // The on-device pass starts directly, on the bundled Whisper model —
        // no mode dialog and no model download.
        assertDoesNotExist(
            app.buttons["Detect on This Device"],
            named: "mode dialog on first tap",
            timeout: 1
        )
        // The indicator sits on the Library root, not inside All.
        openSection("Library", in: app)
        let indicator = app.buttons["Ad Detection Queue Indicator"]
        assertExists(indicator, named: "indicator after first tap", timeout: 10)
    }

    @MainActor
    func testSeededAdDetectionQueueShowsFinishedFailures() throws {
        let app = makeSeededApp(seedsBadAudioURL: true)
        app.launch()

        openAllPlaylist(in: app)
        let episodeRow = seededEpisodeRow(in: app)
        assertExists(episodeRow, named: "seeded inbox episode row")
        episodeRow.press(forDuration: 1.2)
        let detectAction = app.buttons["Detect Ads"].firstMatch
        assertExists(detectAction, named: "Detect Ads context action")
        detectAction.tap()

        // The bad audio URL fails the download immediately; the drain ends
        // and the indicator shows its brief finished state (failure-tinted).
        // The indicator sits on the Library root, not inside All.
        openSection("Library", in: app)
        let indicator = app.buttons["Ad Detection Queue Indicator"]
        assertExists(indicator, named: "finished indicator", timeout: 10)
        attachSmokeScreenshot(named: "adqueue_indicator_finished_tinted")

        // The finished indicator hides itself after a few seconds, so open
        // Downloads directly; its Ad Detection section keeps the outcomes.
        openSection("Downloads", in: app)
        assertExists(app.navigationBars["Downloads"], named: "Downloads root")
        assertExists(
            app.descendants(matching: .any)
                .matching(identifier: "ad-detection-queue-row-ui-test-episode-1")
                .firstMatch,
            named: "failed episode outcome row",
            timeout: 10
        )
        attachSmokeScreenshot(named: "adqueue_downloads_finished_failure")
    }

    @MainActor
    func testSeededCompactLibraryEpisodeBackReturnsToPodcast() throws {
        let app = makeSeededApp()
        app.launch()

        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()

        assertExists(app.staticTexts["Episodes"], named: "podcast detail episodes section")
        let podcastEpisode = seededEpisodeRow(in: app)
        assertExists(podcastEpisode, named: "podcast detail seeded episode")
        podcastEpisode.tap()

        assertNowPlayingOverlay(in: app)
        dismissNowPlayingOverlay(in: app)
        assertExists(app.buttons["Open Now Playing"], named: "mini-player after playing library episode")
        assertExists(app.staticTexts["Episodes"], named: "podcast detail after dismissing Now Playing")
        assertExists(seededEpisodeRow(in: app), named: "podcast episode row after playing episode")
        attachSmokeScreenshot(named: "compact_podcast_detail_after_episode_play")
    }

    @MainActor
    func testSeededNowPlayingProgressCanScrub() throws {
        let app = makeSeededApp()
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")

        let initialValue = progress.value as? String
        let start = progress.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5))
        let end = progress.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.5))
        start.press(forDuration: 0.08, thenDragTo: end)

        let scrubbed = NSPredicate { object, _ in
            guard let element = object as? XCUIElement,
                  let value = element.value as? String else {
                return false
            }

            return value != initialValue && !value.hasPrefix("0:00 elapsed")
        }
        let expectation = XCTNSPredicateExpectation(predicate: scrubbed, object: progress)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 4), .completed)
        attachSmokeScreenshot(named: "now_playing_scrubbed")
    }

    @MainActor
    func testSeededShowNotesTimestampTapStartsPlaybackAtThatTime() throws {
        let app = makeSeededApp()
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)
        openEpisodeDetailFromContextMenu(seededEpisodeRow(in: app), in: app, named: "inbox episode")

        let timestampLink = app.links["1:30"]
        scrollUntilExists(timestampLink, in: app, maxSwipes: 8)
        XCTAssertTrue(timestampLink.isHittable)
        // iOS 27's suggested glyph-edge hit point misses this native Text
        // link. Target its visible center; keep the actual seek assertion.
        timestampLink.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        // A timestamp tap starts playback without presenting Now Playing, so
        // the mini player is the way in to read the position.
        let openNowPlaying = app.buttons["Open Now Playing"]
        assertExists(openNowPlaying, named: "mini player after timestamp tap")
        openNowPlaying.tap()
        assertNowPlayingOverlay(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")
        waitForPlaybackElapsed(progress, in: 90..<100, timeout: 8)
        attachSmokeScreenshot(named: "show_notes_timestamp_seek")
    }

    @MainActor
    func testSeededNowPlayingCanDismissFromContentArea() throws {
        let app = makeSeededApp()
        app.launchArguments.append("--opencast-frame-probe")
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        RunLoop.current.run(until: Date.now.addingTimeInterval(2))
        waitForExternalTraceIfRequested(
            environmentKey: Self.nowPlayingDismissTraceArmingSecondsEnvironmentKey
        )
        dragDismissNowPlayingOverlayFromArtwork(in: app)
        XCTAssertTrue(nowPlayingOverlay(in: app).absentOrWait(timeout: 5))
        assertExists(app.buttons["Open Now Playing"], named: "mini-player after content-area dismiss")
        let summary = captureFramePacingSummary(in: app, expectedSessions: 2, containing: "card-dismissed")
        XCTAssertTrue(summary.contains("card-dismissed"), "expected warmed dismissal frame data")
    }

    @MainActor
    func testSeededNowPlayingCanDismissAfterBackgroundForeground() throws {
        let app = makeSeededApp()
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        RunLoop.current.run(until: Date.now.addingTimeInterval(1.5))
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "progress before backgrounding")
        let initialProgress = try XCTUnwrap(progress.value as? String)
        XCUIDevice.shared.press(.home)
        RunLoop.current.run(until: Date.now.addingTimeInterval(2))
        app.activate()

        assertNowPlayingOverlay(in: app)
        let catchesUp = NSPredicate { object, _ in
            guard let element = object as? XCUIElement,
                  let value = element.value as? String else {
                return false
            }
            return value != initialProgress
        }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: catchesUp, object: progress)], timeout: 4),
            .completed
        )
        attachSmokeScreenshot(named: "now_playing_progress_after_foreground")
        dragDismissNowPlayingOverlayFromArtwork(in: app)
        XCTAssertTrue(nowPlayingOverlay(in: app).absentOrWait(timeout: 5))
        assertExists(app.buttons["Open Now Playing"], named: "mini-player after foreground dismiss")
    }

    @MainActor
    func testSeededNowPlayingReopenResetsTransientControls() throws {
        let app = makeSeededApp()
        app.launch()
        openSeededNowPlaying(in: app)

        let initialProgress = try XCTUnwrap(playbackProgress(in: app).value as? String)
        dismissNowPlayingOverlay(in: app)
        XCTAssertFalse(playbackProgress(in: app).exists, "Prepared player controls must be hidden from accessibility")

        app.tabBars.buttons["Settings"].tap()
        app.tabBars.buttons["Library"].tap()
        app.buttons["Open Now Playing"].tap()
        assertNowPlayingOverlay(in: app)
        XCTAssertFalse(app.switches["Voice Boost"].exists, "The Audio sheet must not reopen with the card")

        let progress = playbackProgress(in: app)
        let advanced = NSPredicate { object, _ in
            guard let element = object as? XCUIElement,
                  let value = element.value as? String else { return false }
            return value != initialProgress
        }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: advanced, object: progress)], timeout: 10),
            .completed,
            "Reopened progress must reflect playback while the card was hidden"
        )
    }

    @MainActor
    func testSeededCompletedTranscriptMoreMenuOpensTranscript() throws {
        let app = makeSeededApp(seedsCompletedTranscript: true)
        app.launch()

        openSeededNowPlaying(in: app)
        app.buttons["More Actions"].tap()
        let showTranscript = app.buttons["View Transcript"]
        assertHittable(showTranscript, named: "View Transcript More item")
        showTranscript.tap()

        assertNowPlayingPage("Transcript", in: app)
        assertExists(
            app.buttons["Welcome to a deterministic transcript."],
            named: "seeded transcript line"
        )
        // The page keeps the scrubber in reach, unlike the old sheet.
        assertHittable(playbackProgress(in: app), named: "playback progress beside the transcript page")
    }

    @MainActor
    func testSeededAutoSkipPromosAndAdsShowsPillAndJumpsAcrossZone() throws {
        let app = makeSeededApp(
            seedsCompletedTranscript: true,
            seedsCompletedAdAnalysis: true
        )
        app.launch()

        openSeededNowPlaying(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")
        assertExists(autoSkipPill(in: app), named: "auto-skip feedback pill", timeout: 8)
        let elapsed = waitForPlaybackElapsed(progress, atLeast: 8.8, timeout: 8)

        XCTAssertLessThan(
            elapsed,
            15,
            "Seeded auto-skip should jump to the 4-9s zone end early, not merely arrive by normal playback."
        )
        attachSmokeScreenshot(named: "seeded_auto_skip_pill_and_position_jump")

        assertDoesNotExist(autoSkipPill(in: app), named: "expired auto-skip feedback", timeout: 5)
        dismissNowPlayingOverlay(in: app)
        app.buttons["Open Now Playing"].tap()
        assertNowPlayingOverlay(in: app)
        XCTAssertFalse(autoSkipPill(in: app).exists, "Reopening must not replay the previous skip or offer stale Undo")
    }

    @MainActor
    func testSeededAutoSkipWhileCollapsedDoesNotReplayOnOpening() throws {
        let app = makeSeededApp(
            seedsCompletedTranscript: true,
            seedsCompletedAdAnalysis: true,
            seedsEpisodeProgress: true
        )
        app.launchEnvironment["OPENCAST_SEED_EPISODE_PROGRESS_POSITION"] = "3"
        app.launch()

        let miniPlayer = app.buttons["Open Now Playing"]
        assertExists(miniPlayer, named: "restored mini-player")
        let play = app.buttons["Play"].firstMatch
        assertHittable(play, named: "collapsed Play control")
        play.tap()
        assertExists(app.buttons["Pause"].firstMatch, named: "playing collapsed control")

        // Let playback cross the seeded 4–9s zone while the card stays hidden.
        let unexpectedlyPresented = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in self.playbackProgress(in: app).exists },
            object: app
        )
        unexpectedlyPresented.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [unexpectedlyPresented], timeout: 6), .completed)

        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)
        _ = waitForPlaybackElapsed(playbackProgress(in: app), atLeast: 9, timeout: 2)
        XCTAssertFalse(autoSkipPill(in: app).exists, "A skip received while hidden must not announce when opening")
    }

    @MainActor
    func testSeededSpanAtStartAutoSkipStartsAtZoneEnd() throws {
        let app = makeSeededApp(
            seedsCompletedTranscript: true,
            seedsAdAnalysisSpanAtStart: true
        )
        app.launch()

        openSeededNowPlaying(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")
        let elapsed = waitForPlaybackElapsed(progress, atLeast: 3.8, timeout: 3.5)

        XCTAssertLessThan(
            elapsed,
            8,
            "Span-at-start seed should begin at the 0-4s zone end before ordinary playback could advance far beyond it."
        )
        attachSmokeScreenshot(named: "seeded_span_at_start_auto_skip")
    }

    @MainActor
    func testSeededAutoSkipToggleOffLeavesZonesVisibleAndSkippingInert() throws {
        let app = makeSeededApp(
            seedsCompletedTranscript: true,
            seedsCompletedAdAnalysis: true
        )
        app.launch()

        openSettingsScreen("Ad Skipping", in: app)
        let autoSkipToggle = autoSkipSettingsToggle(in: app)
        scrollUntilHittable(autoSkipToggle, in: app)
        assertToggle(autoSkipToggle, isOn: true)
        tapToggle(autoSkipToggle, to: false)

        openSeededNowPlaying(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")
        let elapsedInZone = waitForPlaybackElapsed(progress, in: 4.2..<8.8, timeout: 8)

        assertDoesNotExist(autoSkipPill(in: app), named: "auto-skip feedback pill while disabled", timeout: 1)
        XCTAssertLessThan(elapsedInZone, 8.8)
        attachSmokeScreenshot(named: "seeded_auto_skip_disabled_passes_through_zone")
    }

    @MainActor
    func testSeededSkipSoundFollowsAutoSkipAndKeepsItsChoice() throws {
        let app = makeSeededApp(forcesDarkMode: false, forcesLightMode: true)
        app.launch()

        openSettingsScreen("Ad Skipping", in: app)
        let autoSkipToggle = autoSkipSettingsToggle(in: app)
        let skipSoundRow = app.buttons["ad-skipping-skip-sound-row"]
        let skipSoundFooter = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Plays when an ad is skipped while you are listening.")
        ).firstMatch
        assertHittable(skipSoundRow, named: "Skip Sound row")
        assertToggle(autoSkipToggle, isOn: true)
        XCTAssertTrue(waitForEnabled(skipSoundRow, true), "Skip Sound should be available with Auto-Skip on")
        XCTAssertTrue(settingsRow(skipSoundRow, showsValue: "None"), "Skip Sound should read None by default")
        assertDoesNotExist(skipSoundFooter, named: "Skip Sound footer sentence with None")

        tapToggle(autoSkipToggle, to: false)
        XCTAssertTrue(waitForEnabled(skipSoundRow, false), "Skip Sound should be disabled with Auto-Skip off")
        tapToggle(autoSkipToggle, to: true)
        XCTAssertTrue(waitForEnabled(skipSoundRow, true), "Skip Sound should come back with Auto-Skip on")

        skipSoundRow.tap()
        assertScreen("Skip Sound", named: "Skip Sound picker", in: app)
        let noneOption = app.buttons["skip-sound-option-none"]
        let vinylScratchOption = app.buttons["skip-sound-option-vinyl-scratch"]
        assertHittable(vinylScratchOption, named: "Vinyl Scratch option")
        for id in ["rewind", "cassette", "guitar-riff"] {
            assertExists(app.buttons["skip-sound-option-\(id)"], named: "\(id) option")
        }
        // The system file importer is not driven here; CustomSkipSoundTests
        // covers the import itself.
        let importRow = app.buttons["skip-sound-import"]
        assertExists(importRow, named: "Add Sound row")
        XCTAssertEqual(importRow.label, "Add Sound…", "With no sound of your own the import row should read Add Sound…")
        assertDoesNotExist(app.buttons["skip-sound-option-custom"], named: "custom sound row with none imported")
        assertDoesNotExist(
            app.staticTexts["Your own sound plays at the volume it was recorded at."],
            named: "custom sound footer with none imported"
        )
        XCTAssertTrue(waitForSelection(of: noneOption), "None should start selected")
        vinylScratchOption.tap()
        XCTAssertTrue(waitForSelection(of: vinylScratchOption), "Vinyl Scratch should be selected after tapping it")
        XCTAssertFalse(noneOption.isSelected, "None should no longer be selected")
        attachSmokeScreenshot(named: "settings_skip_sound_picker")

        tapBackButton(in: app)
        assertScreen("Ad Skipping", named: "Ad Skipping screen after choosing a sound", in: app)
        XCTAssertTrue(settingsRow(skipSoundRow, showsValue: "Vinyl Scratch"), "Skip Sound should read Vinyl Scratch")
        assertExists(skipSoundFooter, named: "Skip Sound footer sentence with a sound chosen")
        attachSmokeScreenshot(named: "settings_ad_skipping_skip_sound_chosen")

        tapToggle(autoSkipToggle, to: false)
        XCTAssertTrue(waitForEnabled(skipSoundRow, false), "Skip Sound should be disabled with Auto-Skip off")
        XCTAssertTrue(settingsRow(skipSoundRow, showsValue: "Vinyl Scratch"), "Auto-Skip off should keep the choice")
        tapToggle(autoSkipToggle, to: true)
        XCTAssertTrue(waitForEnabled(skipSoundRow, true), "Skip Sound should come back with Auto-Skip on")

        // UI-test launches keep their store in memory, so a relaunch reseeds
        // it; reopening the screen is the round trip here, and
        // PlaybackSettingsStoreTests reloads the choice from a saved store.
        openSettingsScreen("Ad Skipping", in: app)
        XCTAssertTrue(settingsRow(skipSoundRow, showsValue: "Vinyl Scratch"), "The choice should survive reopening the screen")
        skipSoundRow.tap()
        assertScreen("Skip Sound", named: "Skip Sound picker reopened", in: app)
        XCTAssertTrue(waitForSelection(of: vinylScratchOption), "Vinyl Scratch should still be selected")
    }

    @MainActor
    func testSeededStaleAdAnalysisSkipsNothingAndOffersRerun() throws {
        let app = makeSeededApp(
            seedsCompletedTranscript: true,
            seedsStaleAdAnalysis: true
        )
        app.launch()

        openSeededNowPlaying(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")
        _ = waitForPlaybackElapsed(progress, in: 4.2..<8.8, timeout: 8)
        assertDoesNotExist(autoSkipPill(in: app), named: "auto-skip feedback pill for stale analysis", timeout: 1)
        attachSmokeScreenshot(named: "seeded_stale_ad_analysis_offers_rerun")
    }

    @MainActor
    func testSeededAutoSkipPillTapUndoesSkipAndZonePlaysThrough() throws {
        let app = makeSeededApp(
            seedsCompletedTranscript: true,
            seedsCompletedAdAnalysis: true
        )
        app.launch()

        openSeededNowPlaying(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")
        let pill = autoSkipPill(in: app)
        assertExists(pill, named: "auto-skip feedback pill", timeout: 8)
        // The pill is a button wrapping a label; both carry the identifier, so
        // tap the button element specifically.
        app.buttons["Skipped promo"].firstMatch.tap()

        // The undo seek lands at the zone start (4s) with .scrub intent: the
        // zone must play through once instead of re-skipping.
        let elapsedInZone = waitForPlaybackElapsed(progress, in: 4.2..<8.8, timeout: 6)
        XCTAssertLessThan(elapsedInZone, 8.8, "Undo should land back inside the 4-9s zone.")
        assertDoesNotExist(pill, named: "auto-skip pill after undo (no re-skip)", timeout: 1)
        _ = waitForPlaybackElapsed(progress, atLeast: 9.2, timeout: 8)
        attachSmokeScreenshot(named: "seeded_auto_skip_pill_undo_plays_through")
    }

    @MainActor
    func testSeededOutdatedPolicyAnalysisSkipsNothing() throws {
        let app = makeSeededApp(
            seedsCompletedTranscript: true,
            seedsOutdatedPolicyAdAnalysis: true
        )
        app.launch()

        openSeededNowPlaying(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")
        _ = waitForPlaybackElapsed(progress, in: 4.2..<8.8, timeout: 8)
        assertDoesNotExist(
            autoSkipPill(in: app),
            named: "auto-skip feedback pill for outdated-policy analysis",
            timeout: 1
        )
        attachSmokeScreenshot(named: "seeded_outdated_policy_ad_analysis_offers_rerun")
    }

    @MainActor
    func testSeededLowConfidenceAnalysisRendersDimmedZoneWithoutAutoSkip() throws {
        let app = makeSeededApp(
            seedsCompletedTranscript: true,
            seedsLowConfidenceAdAnalysis: true
        )
        app.launch()

        openSeededNowPlaying(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")

        // The sub-floor spans are display-only: playback passes straight
        // through 4-9s with no pill and no jump.
        let elapsedInZone = waitForPlaybackElapsed(progress, in: 4.2..<8.8, timeout: 8)
        XCTAssertLessThan(elapsedInZone, 8.8)
        assertDoesNotExist(
            autoSkipPill(in: app),
            named: "auto-skip feedback pill for display-only zone",
            timeout: 1
        )
        // Screenshot once the thumb has cleared the first zone so both dimmed
        // zones (4-9s and 100-160s) are visible on the bar.
        _ = waitForPlaybackElapsed(progress, atLeast: 10, timeout: 6)
        attachSmokeScreenshot(named: "seeded_low_confidence_dimmed_zone_no_auto_skip")
    }

    /// Device proof leg: drives the REAL app container (no seeding) on
    /// a simulator that already holds the bugged-pod episode with a completed
    /// live `promo_ad_breaks_v2` analysis. Verifies the intro-pod auto-skip on
    /// the actual bug-report audio and the pill-tap undo returning into the
    /// pod. Opt-in because it depends on that pre-arranged container state.
    @MainActor
    func testOptInRealLibraryBugEpisodeAutoSkipAndPillUndoProof() throws {
        guard optionalEnvironmentValue("OPENCAST_RUN_STEP4_BUG_EPISODE_UNDO_PROOF") == "1" else {
            throw XCTSkip("Set OPENCAST_RUN_STEP4_BUG_EPISODE_UNDO_PROOF=1 with the bugged-pod episode prepared in the real simulator container.")
        }

        let app = XCUIApplication()
        app.launch()

        // Load a different episode first: while the bugged episode is the
        // live player session, lifecycle flushes re-persist its position and
        // defeat Clear Progress.
        let otherRow = app.buttons.matching(
            NSPredicate(
                format: "label CONTAINS %@ AND identifier BEGINSWITH %@",
                "This American Life",
                "episode-row"
            )
        ).firstMatch
        assertExists(otherRow, named: "decoy episode row", timeout: 10)
        otherRow.tap()
        let nowPlayingCard = app.scrollViews["Now Playing"].firstMatch
        assertExists(nowPlayingCard, named: "Now Playing for decoy episode", timeout: 10)
        nowPlayingCard.swipeDown(velocity: .fast)
        RunLoop.current.run(until: Date.now.addingTimeInterval(1.0))

        let episodeRow = app.buttons.matching(
            NSPredicate(
                format: "label CONTAINS %@ AND identifier BEGINSWITH %@",
                "TAFS World Cup episode",
                "episode-row"
            )
        ).firstMatch
        assertExists(episodeRow, named: "bugged-pod episode row", timeout: 10)
        // A plain row tap starts playback; the context menu reaches the detail
        // view without touching the saved position.
        episodeRow.press(forDuration: 1.0)
        let viewDetails = app.buttons["Go to Episode"].firstMatch
        assertExists(viewDetails, named: "Go to Episode menu item", timeout: 5)
        viewDetails.tap()

        // Reset progress so playback starts ahead of the intro pod (0:51-2:21).
        let actionsButton = app.buttons["Episode Actions"].firstMatch
        assertExists(actionsButton, named: "Episode Actions menu", timeout: 8)
        actionsButton.tap()
        attachSmokeScreenshot(named: "auto_skip_bug_episode_actions_menu")
        let clearProgress = app.descendants(matching: .any)["Clear Progress"].firstMatch
        if clearProgress.existsOrWait(timeout: 3), clearProgress.isEnabled {
            clearProgress.tap()
            // The menu action opens a confirmation dialog whose destructive
            // "Clear Progress" button performs the actual reset.
            let confirmClear = app.sheets.buttons["Clear Progress"].firstMatch
            assertExists(confirmClear, named: "Clear Progress confirmation", timeout: 5)
            confirmClear.tap()
            RunLoop.current.run(until: Date.now.addingTimeInterval(1.0))
        } else {
            XCTFail("Clear Progress menu item not found or disabled; cannot start ahead of the intro pod.")
        }

        // With the decoy episode holding the live session, the cleared
        // progress sticks; Play Episode loads the bugged episode from 0:00.
        let playButton = app.buttons["Play Episode"].firstMatch
        assertExists(playButton, named: "Play Episode button", timeout: 8)
        let dismissDeadline = Date.now.addingTimeInterval(6)
        while !playButton.isHittable, Date.now < dismissDeadline {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.5))
        }
        playButton.tap()

        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control", timeout: 10)
        let startElapsed = waitForPlaybackElapsed(progress, in: 0..<45, timeout: 8)
        XCTAssertLessThan(startElapsed, 45, "Playback must start ahead of the intro pod.")

        // The intro pod starts at ~0:51; the auto-skip jumps to ~2:21. Tap
        // the pill immediately — it auto-dismisses 2.5s after appearing.
        let pill = app.buttons["Skipped promo"].firstMatch
        assertExists(pill, named: "auto-skip pill on the intro pod", timeout: 75)
        pill.tap()
        attachSmokeScreenshot(named: "auto_skip_bug_episode_intro_auto_skip_pill_tapped")
        // Undo returns into the pod and plays through without re-skipping.
        // This device's live analysis marks the intro pod at ~0:50-2:10, so
        // anything under 2:00 is unambiguously "back inside".
        let backInside = waitForPlaybackElapsed(progress, in: 49..<120, timeout: 8)
        attachSmokeScreenshot(named: "auto_skip_bug_episode_pill_undo_back_inside_pod")
        XCTAssertLessThan(backInside, 120)
        assertDoesNotExist(pill, named: "pill after undo (no immediate re-skip)", timeout: 1)
        let playingThrough = waitForPlaybackElapsed(progress, atLeast: backInside + 6, timeout: 15)
        XCTAssertLessThan(
            playingThrough,
            125,
            "Playback should continue inside the disarmed pod instead of re-skipping."
        )
        attachSmokeScreenshot(named: "auto_skip_bug_episode_pill_undo_playthrough")
    }

    @MainActor
    func testSeededCompactSmokeScreenshots() throws {
        let app = makeSeededApp()
        app.launch()

        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")

        libraryPodcast.tap()
        assertExists(app.staticTexts["Episodes"], named: "podcast detail episodes section")
        assertExists(seededEpisodeRow(in: app), named: "podcast detail seeded episode")
        attachSmokeScreenshot(named: "podcast_detail")
        // The rewritten podcast detail fills the default scan band with its
        // dark hero header, so measure the plate in the episode card's own
        // vertical band instead.
        let episodeRowFrame = seededEpisodeRow(in: app).frame
        let appHeight = app.windows.firstMatch.frame.height
        assertCompactCardPlateIsInset(
            named: "podcast detail compact card plate",
            verticalBand: (
                start: episodeRowFrame.minY / appHeight,
                end: episodeRowFrame.maxY / appHeight
            )
        )

        tapBackButton(in: app)
        assertExists(libraryPodcast, named: "Library root after podcast detail")

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        openCurrentEpisodeDetailFromNowPlaying(in: app)
        assertExists(episodePlaybackControl(in: app), named: "episode playback control")
        assertExists(app.staticTexts["Show Notes"], named: "episode show notes heading")
        attachSmokeScreenshot(named: "episode_detail")

        app.buttons["Open Now Playing"].tap()
        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control")
        XCTAssertTrue(app.buttons["Pause"].existsOrWait(timeout: 5) || app.buttons["Play"].exists)
        assertPlayerUtilityControlsExist(in: app)

        dismissNowPlayingOverlay(in: app)
        tapBackButton(in: app)
        openAllPlaylist(in: app)
        let inboxEpisodeAfterPlayback = seededEpisodeRow(in: app)
        assertExists(inboxEpisodeAfterPlayback, named: "All playlist after playback")
        scrollClearOfMiniPlayer(inboxEpisodeAfterPlayback, in: app, fully: true)
        assertMiniPlayerDoesNotCover(inboxEpisodeAfterPlayback, named: "seeded inbox episode", in: app)
        attachSmokeScreenshot(named: "inbox_compact")
        assertCompactCardPlateIsInset(named: "Inbox compact card plate")

        openLibrary(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast with mini-player")
        assertMiniPlayerDoesNotCover(libraryPodcast, named: "seeded library podcast", in: app)
        attachSmokeScreenshot(named: "library_compact")
        assertCompactCardPlateIsInset(named: "Library compact card plate")

        app.buttons["Open Now Playing"].tap()
        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control")
        assertPlayerUtilityControlsExist(in: app)
        attachSmokeScreenshot(named: "now_playing_expanded")

        dismissNowPlayingOverlay(in: app)
        assertExists(libraryPodcast, named: "Library after dismissing Now Playing")
        assertMiniPlayerDoesNotCover(libraryPodcast, named: "seeded library podcast after dismiss", in: app)
        attachSmokeScreenshot(named: "library_compact_after_dismiss")

        openSettingsScreen("iCloud Sync", in: app)
        assertExists(syncStatusTitle(in: app), named: "iCloud sync status")
        attachSmokeScreenshot(named: "settings_sync")

        openSettingsScreen("Storage", in: app)
        let downloadsRow = app.buttons["Settings Row Downloads"]
        scrollUntilExists(downloadsRow, in: app)
        assertExists(app.staticTexts["Feed Cache"], named: "Feed Cache row")
        assertExists(app.staticTexts["Artwork Cache"], named: "Artwork Cache row")
        assertExists(downloadsRow, named: "Downloads routing row")
        attachSmokeScreenshot(named: "settings_storage")

        openSettings(in: app)
        let diagnosticsLink = app.buttons["Settings Row Diagnostics"]
        scrollUntilHittable(diagnosticsLink, in: app)
        scrollUntilMiniPlayerDoesNotCover(diagnosticsLink, in: app)
        assertMiniPlayerDoesNotCover(diagnosticsLink, named: "Diagnostics row", in: app)
        diagnosticsLink.tap()

        let repairButton = app.buttons["Repair Sync Duplicates"]
        scrollUntilHittable(repairButton, in: app)
        scrollUntilMiniPlayerDoesNotCover(repairButton, in: app)
        assertMiniPlayerDoesNotCover(repairButton, named: "Repair Sync Duplicates button", in: app)
        repairButton.tap()
        assertExists(app.staticTexts["Last Repair, No Issues"], named: "No Issues repair result")
        assertExists(app.staticTexts["Duplicate Rows"], named: "Duplicate Rows repair result")
        attachSmokeScreenshot(named: "settings_sync_repair")
    }

    @MainActor
    func testSeededCompletedDownloadSmokeScreenshots() throws {
        let app = makeSeededApp(seedsCompletedDownload: true)
        app.launch()

        assertExists(app.tabBars.buttons["Library"], named: "Library tab")
        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        openCurrentEpisodeDetailFromNowPlaying(in: app)
        assertExists(episodePlaybackControl(in: app), named: "episode playback control")
        let downloadedButton = app.buttons["Downloaded"]
        assertExists(downloadedButton, named: "Downloaded button")
        assertExists(elementContaining(label: "Downloaded", in: app), named: "downloaded metadata chip")
        attachSmokeScreenshot(named: "episode_detail_completed_download")

        downloadedButton.tap()
        assertExists(app.buttons["Delete Download"], named: "Delete Download menu action")
        attachSmokeScreenshot(named: "episode_detail_downloaded_menu")
        dismissContextualMenu(in: app)

        // Download settings live in the Downloads tab; Storage routes there.
        openSettingsScreen("Storage", in: app)
        let downloadsRow = app.buttons["Settings Row Downloads"]
        scrollUntilHittable(downloadsRow, in: app)
        assertExists(elementContaining(label: "1 episode,", in: app), named: "Storage downloads summary")
        downloadsRow.tap()
        assertScreen("Download Settings", named: "Download Settings from Storage", in: app)
        XCTAssertTrue(sectionItem("Downloads", in: app).isSelected, "Storage should switch to the Downloads tab")
        let deleteAllDownloadsButton = app.buttons["Delete All Downloads"]
        scrollUntilHittable(deleteAllDownloadsButton, in: app)
        assertExists(deleteAllDownloadsButton, named: "Delete All Downloads button")
        attachSmokeScreenshot(named: "download_settings")
    }

    @MainActor
    func testSeededDownloadsTabLocalPlaybackAndEditSelection() throws {
        let app = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true,
            seedsCompletedDownload: true
        )
        app.launch()

        assertSectionItemExists("Downloads", named: "Downloads tab", in: app)
        let downloadsTab = sectionItem("Downloads", in: app)
        assertHittable(downloadsTab, named: "Downloads tab")
        downloadsTab.tap()

        assertScreen("Downloads", named: "Downloads navigation bar", in: app)
        // Downloads lists completed episodes under their show; there is no
        // separate "Downloaded" section.
        assertExists(
            app.buttons.matching(identifier: Self.seededEpisodeRowIdentifier).firstMatch,
            named: "downloaded episode row"
        )
        let options = app.navigationBars["Downloads"].buttons["Download Options"]
        assertHittable(options, named: "Download Options menu")
        options.tap()
        let storageButton = app.buttons["Storage"].firstMatch
        assertHittable(storageButton, named: "Downloads Storage menu item")
        storageButton.tap()
        assertScreen("Storage", named: "Downloads Storage screen", in: app)
        assertExists(
            app.descendants(matching: .any)["downloads-storage-graph"],
            named: "Downloads storage graph"
        )
        assertExists(elementContaining(label: "1 episode,", in: app), named: "Downloads storage caption")
        let legendRow = app.buttons["download-podcast-\(Self.seededFeedURL)"]
        assertHittable(legendRow, named: "downloaded podcast legend row")
        // One tap pushes the show's download settings once, so one Back
        // returns to Storage.
        legendRow.tap()
        assertScreen("UI Test Show", named: "show download settings from the legend", in: app)
        tapBackButton(in: app)
        assertScreen("Storage", named: "Storage after the show's settings", in: app)
        tapBackButton(in: app)
        assertScreen("Downloads", named: "Downloads after Storage", in: app)

        let downloadedRowButton = app.buttons.matching(identifier: Self.seededEpisodeRowIdentifier).firstMatch
        scrollUntilHittable(downloadedRowButton, in: app)
        assertHittable(downloadedRowButton, named: "downloaded episode playback row")
        downloadedRowButton.tap()

        assertNowPlayingOverlay(in: app)
        XCTAssertFalse(app.alerts["Playback Failed"].existsOrWait(timeout: 2))
        dismissNowPlayingOverlay(in: app)

        let miniPlayer = app.buttons["Open Now Playing"]
        assertExists(miniPlayer, named: "mini-player after local playback")

        let editButton = toolbarButton("Edit", in: "Downloads", of: app)
        assertHittable(editButton, named: "Downloads Edit button")
        editButton.tap()

        assertDoesNotExist(
            app.descendants(matching: .any)
                .matching(identifier: Self.seededEpisodeRowIdentifier)
                .firstMatch,
            named: "download playback row while editing",
            timeout: 5
        )
        let selectionRow = app.descendants(matching: .any)
            .matching(identifier: Self.seededDownloadSelectionRowIdentifier)
            .firstMatch
        scrollUntilHittable(selectionRow, in: app)
        assertHittable(selectionRow, named: "download selection row")
        selectionRow.tap()

        assertExists(miniPlayer, named: "mini-player after selecting a download")

        let deleteSelected = app.buttons["downloads-delete-selected"]
        XCTAssertEqual(deleteSelected.label, "Delete (1)")
        assertMiniPlayerDoesNotCover(
            deleteSelected,
            named: "Delete Selected edit action",
            in: app
        )
        attachSmokeScreenshot(named: "downloads_edit_selection_with_mini_player")

        deleteSelected.tap()
        let confirmDeleteSelected = app.buttons["Delete Selected"]
        assertHittable(confirmDeleteSelected, named: "Delete Selected confirmation")
        confirmDeleteSelected.tap()

        assertExists(app.staticTexts["No Downloads"], named: "Downloads empty state after bulk deletion")
        assertDoesNotExist(
            toolbarButton("Done", in: "Downloads", of: app),
            named: "Done button after deleting the final completed download",
            timeout: 5
        )
    }

    @MainActor
    func testSeededDownloadSettingsScreensAndPodcastMenuEntry() throws {
        let app = makeSeededApp(seedsCompletedDownload: true)
        app.launch()

        openSection("Downloads", in: app)
        let downloadsBar = app.navigationBars["Downloads"]
        assertExists(downloadsBar, named: "Downloads navigation bar")
        let options = downloadsBar.buttons["Download Options"]
        assertHittable(options, named: "Download Options menu")
        options.tap()
        let settingsButton = app.buttons["Download Settings"].firstMatch
        assertHittable(settingsButton, named: "Download Settings menu item")
        settingsButton.tap()

        assertScreen("Download Settings", named: "Download Settings screen", in: app)
        let wifiOnly = app.switches["download-settings-wifi-only-toggle"]
        assertExists(wifiOnly, named: "Wi-Fi Only toggle")
        XCTAssertEqual(wifiOnly.value as? String, "1", "Wi-Fi Only for Automatic Downloads ships on")
        assertExists(
            app.descendants(matching: .any)["download-settings-keep-limit-picker"],
            named: "default Keep Downloaded picker"
        )
        let autoDelete = app.switches["download-settings-auto-delete-toggle"]
        assertExists(autoDelete, named: "Delete Downloads After Played toggle")
        XCTAssertEqual(autoDelete.value as? String, "0", "Delete Downloads After Played ships off")
        let showRow = app.buttons["download-settings-show-\(Self.seededFeedURL)"]
        scrollUntilHittable(showRow, in: app)
        assertExists(
            elementContaining(label: "Manual · Default (No Limit)", in: app),
            named: "show row summary before any change"
        )
        attachSmokeScreenshot(named: "download_settings_screen")
        showRow.tap()

        assertScreen("UI Test Show", named: "show download settings", in: app)
        let autoDownload = app.switches["podcast-download-settings-auto-download-toggle"]
        assertExists(autoDownload, named: "Download New Episodes toggle")
        XCTAssertEqual(autoDownload.value as? String, "0", "Download New Episodes ships off")
        let keepLimit = app.buttons["podcast-download-settings-keep-limit-picker"]
        assertHittable(keepLimit, named: "show Keep Downloaded picker")
        assertExists(elementContaining(label: "Default (No Limit)", in: app), named: "show limit following the default")
        assertExists(elementContaining(label: "1 episode,", in: app), named: "show's downloaded summary")
        assertExists(app.buttons["Delete This Show’s Downloads"], named: "Delete This Show's Downloads button")

        keepLimit.tap()
        let threeEpisodes = app.buttons["3 Episodes"].firstMatch
        assertHittable(threeEpisodes, named: "3 Episodes limit option")
        threeEpisodes.tap()
        assertExists(elementContaining(label: "3 Episodes", in: app), named: "show limit after choosing 3 Episodes")
        // The seeded show's only episode is already downloaded, so turning
        // it on schedules nothing new to download.
        tapToggle(autoDownload, to: true)
        attachSmokeScreenshot(named: "podcast_download_settings_pushed")

        tapBackButton(in: app)
        assertScreen("Download Settings", named: "Download Settings after the show", in: app)
        assertExists(
            elementContaining(label: "Downloads new episodes · Keep 3", in: app),
            named: "show row summary after the changes"
        )

        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertExists(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()
        let actionsButton = app.buttons["Podcast Actions"]
        assertHittable(actionsButton, named: "podcast actions menu")
        actionsButton.tap()
        let menuEntry = app.buttons["Download Settings…"]
        assertHittable(menuEntry, named: "Download Settings… menu action")
        attachSmokeScreenshot(named: "podcast_actions_download_settings")
        menuEntry.tap()

        assertScreen("UI Test Show", named: "show download settings sheet", in: app)
        assertExists(
            app.switches["podcast-download-settings-auto-download-toggle"],
            named: "Download New Episodes toggle in the sheet"
        )
        assertExists(elementContaining(label: "3 Episodes", in: app), named: "sheet showing the saved limit")
        attachSmokeScreenshot(named: "podcast_download_settings_sheet")
        let doneButton = toolbarButton("Done", in: "UI Test Show", of: app)
        assertHittable(doneButton, named: "sheet Done button")
        doneButton.tap()
        // The show's own screen shares the sheet's title, so the sheet's
        // Done button is what must go.
        assertDoesNotExist(doneButton, named: "show download settings sheet after Done", timeout: 5)
        assertHittable(actionsButton, named: "podcast detail after closing the sheet")
    }

    @MainActor
    func testSeededDownloadsGroupByShowSectionShowsCountSizeAndLimitChip() throws {
        let app = makeSeededApp(seedsCompletedDownload: true)
        app.launch()

        openSection("Downloads", in: app)
        assertScreen("Downloads", named: "Downloads navigation bar", in: app)

        let options = toolbarButton("Download Options", in: "Downloads", of: app)
        assertHittable(options, named: "Download Options menu")
        options.tap()
        let groupByShow = app.buttons["Group by Show"].firstMatch
        assertHittable(groupByShow, named: "Group by Show toggle")
        groupByShow.tap()

        let section = app.descendants(matching: .any)
            .matching(identifier: "download-show-section-\(Self.seededFeedURL)")
            .firstMatch
        assertExists(section, named: "seeded show section")
        // Scoped to the header: the storage legend renders the same text.
        let sectionDetail = section.staticTexts
            .matching(NSPredicate(format: "label MATCHES %@", "1 episode · [0-9.,]+ (bytes|KB|MB|GB)"))
            .firstMatch
        assertExists(sectionDetail, named: "show section count and size")
        let chip = app.descendants(matching: .any)
            .matching(identifier: "download-show-limit-\(Self.seededFeedURL)")
            .firstMatch
        assertExists(chip, named: "show section limit chip")
        XCTAssertTrue(
            chip.label.contains("No Limit"),
            "The chip should name the default limit, got \(chip.label)"
        )
        let row = app.buttons.matching(identifier: Self.seededEpisodeRowIdentifier).firstMatch
        assertExists(row, named: "download row inside the show section")
        attachSmokeScreenshot(named: "downloads_group_by_show")

        let toggle = app.buttons["download-show-toggle-\(Self.seededFeedURL)"]
        assertHittable(toggle, named: "show section collapse control")
        toggle.tap()
        assertDoesNotExist(row, named: "download row in a collapsed section", timeout: 5)
        assertExists(section, named: "collapsed show section header")
        toggle.tap()
        assertExists(row, named: "download row after expanding")

        chip.tap()
        assertScreen("UI Test Show", named: "show download settings from the chip", in: app)
        tapBackButton(in: app)
        assertScreen("Downloads", named: "Downloads after the show's settings", in: app)

        options.tap()
        assertHittable(groupByShow, named: "Group by Show toggle to turn off")
        groupByShow.tap()
        assertDoesNotExist(section, named: "show section after turning grouping off", timeout: 5)
    }

    /// The Downloads empty state is a List row: taps on its blank space and
    /// its text stay on Downloads, and its Download Settings button opens the
    /// settings.
    @MainActor
    func testSeededDownloadsEmptyStateOpensSettingsOnlyFromItsButton() throws {
        let app = makeSeededApp()
        app.launch()

        openSection("Downloads", in: app)
        assertScreen("Downloads", named: "Downloads navigation bar", in: app)
        let card = app.cells.containing(NSPredicate(format: "label == %@", "No Downloads")).firstMatch
        assertExists(card, named: "Downloads empty state")
        let settingsButton = card.buttons["Download Settings"]
        assertHittable(settingsButton, named: "empty state's Download Settings button")

        card.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.5)).tap()
        XCTAssertFalse(
            waitForScreen("Download Settings", in: app, timeout: 3),
            "A tap on the empty state's blank space should not open Download Settings"
        )
        app.staticTexts["No Downloads"].tap()
        XCTAssertFalse(
            waitForScreen("Download Settings", in: app, timeout: 3),
            "A tap on the empty state's title should not open Download Settings"
        )

        settingsButton.tap()
        assertScreen("Download Settings", named: "Download Settings from the empty state", in: app)
        tapBackButton(in: app)
        assertScreen("Downloads", named: "Downloads after Download Settings", in: app)
        assertExists(card, named: "Downloads empty state after Download Settings")
    }

    @MainActor
    func testSeededTranscriptAndSpeechModelSmoke() throws {
        let app = makeSeededApp(
            seedsCompletedDownload: true,
            seedsTranscriptionModel: true,
            seedsCompletedTranscript: true,
            seedsCompletedAdAnalysis: true
        )
        // The transcript menu checks below expect no ad-analysis token, which a
        // build with Config/Secrets.xcconfig would otherwise carry.
        app.launch()

        openSettingsScreen("Transcription", in: app)
        // Fast ships with the app; Accurate is the downloaded model.
        let fastChoice = app.buttons["Fast"]
        scrollUntilExists(fastChoice, in: app)
        assertExists(fastChoice, named: "Fast model choice")
        assertExists(elementContaining(label: "Built In", in: app), named: "built-in Fast model status")
        assertDoesNotExist(app.buttons["Install Model"], named: "Install Model for the built-in Fast model", timeout: 1)
        app.buttons["Accurate"].tap()
        let installedStatus = elementContaining(label: "Installed", in: app)
        scrollUntilExists(installedStatus, in: app)
        assertExists(installedStatus, named: "installed Accurate model status")
        assertExists(app.buttons["Delete Model"], named: "Delete Model for the downloaded Accurate model")
        attachSmokeScreenshot(named: "settings_whisper_accurate_installed")
        app.buttons["Fast"].tap()

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()
        assertNowPlayingOverlay(in: app)

        let moreMenuButton = app.buttons["More Actions"]
        assertExists(moreMenuButton, named: "now playing more actions menu")
        moreMenuButton.tap()
        let viewTranscriptItem = app.buttons["View Transcript"]
        assertExists(viewTranscriptItem, named: "View Transcript action")
        viewTranscriptItem.tap()
        assertNowPlayingPage("Transcript", in: app)
        assertExists(app.buttons["Welcome to a deterministic transcript."], named: "transcript page line")
        attachSmokeScreenshot(named: "now_playing_transcript_page")

        openCurrentEpisodeDetailFromNowPlaying(in: app)

        let readTranscriptButton = app.buttons["Read Transcript"]
        scrollUntilHittable(readTranscriptButton, in: app)
        assertExists(readTranscriptButton, named: "Read Transcript button")
        attachSmokeScreenshot(named: "episode_detail_transcript_entry")
        readTranscriptButton.tap()

        assertExists(app.staticTexts["Transcript"], named: "Transcript route title")
        assertExists(app.buttons["Welcome to a deterministic transcript."], named: "seeded transcript line")
        let annotatedSponsorRow = app.buttons.matching(NSPredicate(
            format: "label == %@ AND value CONTAINS %@",
            "This row is brought to you by Seed Sponsor.",
            "Sponsor segment, Seed Sponsor"
        )).firstMatch
        assertExists(annotatedSponsorRow, named: "seeded sponsor transcript line with promo/ad span")
        attachSmokeScreenshot(named: "episode_transcript_seeded")

        app.buttons["Search Transcript"].tap()
        let searchField = app.textFields["Search Transcript"]
        assertExists(searchField, named: "transcript search field")
        searchField.tap()
        searchField.typeText("deterministic")
        assertExists(app.staticTexts["1 of 1"], named: "transcript search match count")
        attachSmokeScreenshot(named: "episode_transcript_search")
        app.buttons["Close Search"].tap()
        assertDoesNotExist(searchField, named: "transcript search field after close", timeout: 2)

        // Analysis runs on the device whatever the route, so a current
        // analysis offers a rerun beside Delete.
        openTranscriptOptionsMenu(in: app)
        let reanalyzeButton = app.buttons["Detect Ads Again"]
        assertExists(reanalyzeButton, named: "Reanalyze action for a current analysis")
        XCTAssertTrue(reanalyzeButton.isEnabled, "Reanalyze should be offered without a key")
        assertDoesNotExist(app.buttons["Detect Ads"], named: "Analyze action for a current analysis", timeout: 1)
        assertDoesNotExist(app.buttons["Retry Ad Detection"], named: "Retry action for a current analysis", timeout: 1)
        assertExists(app.buttons["Delete Ad Analysis"], named: "Delete saved promo/ad analysis")
        dismissTranscriptOptionsMenu(in: app)
    }

    @MainActor
    func testSeededNowPlayingMoreMenuOpensTranscriptPage() throws {
        let app = makeSeededApp(
            seedsTranscriptionModel: true,
            seedsCompletedTranscript: true,
            seedsCompletedAdAnalysis: true
        )
        app.launch()

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()
        assertNowPlayingOverlay(in: app)

        let moreMenuButton = app.buttons["More Actions"]
        assertExists(moreMenuButton, named: "now playing more actions menu")
        moreMenuButton.tap()
        let viewTranscriptItem = app.buttons["View Transcript"]
        assertExists(viewTranscriptItem, named: "View Transcript action")
        viewTranscriptItem.tap()

        assertNowPlayingPage("Transcript", in: app)
        assertExists(app.buttons["Welcome to a deterministic transcript."], named: "transcript page line")
        attachSmokeScreenshot(named: "now_playing_transcript_page_standalone")
    }

    @MainActor
    func testOnDemandTranscriptRequestToastOpensEpisodeDescription() throws {
        let app = makeSeededApp(
            seedsCompletedDownload: true,
            completesTranscriptRequests: true
        )
        app.launch()

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()
        assertNowPlayingOverlay(in: app)

        app.buttons["More Actions"].tap()
        let generateTranscript = app.buttons["Generate Transcript"]
        assertHittable(generateTranscript, named: "Generate Transcript action")
        generateTranscript.tap()

        let toast = app.descendants(matching: .any)["Transcription Progress Toast"]
        assertExists(toast, named: "transcription request toast")
        let openEpisodeButton = toast.buttons["Open Episode Description from Local Toast"]
        assertHittable(openEpisodeButton, named: "local toast episode description action", timeout: 10)
        assertHittable(toast.buttons["Dismiss"], named: "separate transcript toast dismiss action")
        openEpisodeButton.tap()

        assertDoesNotExist(nowPlayingOverlay(in: app), named: "Now Playing overlay after toast navigation")
        assertExists(
            episodePlaybackControl(in: app),
            named: "episode description after tapping completed local toast",
            timeout: 10
        )
        assertExists(
            app.buttons["Read Transcript"],
            named: "completed transcript status on episode detail",
            timeout: 10
        )

        let miniPlayer = app.buttons["Open Now Playing"]
        assertHittable(miniPlayer, named: "mini-player after local toast navigation")
        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)
        assertDoesNotExist(
            app.descendants(matching: .any)["Transcription Progress Toast"],
            named: "consumed local toast after reopening Now Playing"
        )
    }

    @MainActor
    func testOptInLiveWorkerAdAnalysisTranscriptScreenshot() throws {
        let transcriptPath = try requireArtifactPath(
            environmentKey: Self.liveAdAnalysisTranscriptPathEnvironmentKey
        )
        let responsePath = try requireArtifactPath(
            environmentKey: Self.liveAdAnalysisResponsePathEnvironmentKey
        )
        let app = makeSeededApp(seedsTranscriptionModel: true)
        app.launchEnvironment[Self.liveAdAnalysisTranscriptPathEnvironmentKey] = transcriptPath
        app.launchEnvironment[Self.liveAdAnalysisResponsePathEnvironmentKey] = responsePath
        app.launch()

        openAllPlaylist(in: app)
        let liveEpisode = liveAdAnalysisEpisodeRow(in: app)
        scrollUntilExists(liveEpisode, in: app, maxSwipes: 3)
        // The artifact seed saves a current analysis but no download.
        openEpisodeDetailFromContextMenu(
            liveEpisode,
            in: app,
            named: "live Worker ad-analysis episode",
            detectAdsTitle: "Detect Ads Again"
        )

        let viewTranscriptButton = app.buttons["Read Transcript"]
        scrollUntilHittable(viewTranscriptButton, in: app)
        viewTranscriptButton.tap()

        assertExists(app.staticTexts["Transcript"], named: "Transcript route title")
        openTranscriptOptionsMenu(in: app)
        assertExists(app.buttons["Delete Ad Analysis"], named: "Delete saved live Worker promo/ad analysis")
        dismissTranscriptOptionsMenu(in: app)

        let cancerResearchRow = app.buttons.matching(NSPredicate(
            format: "label == %@ AND value CONTAINS %@",
            "This episode is brought to you by Cancer Research UK.",
            "Sponsor segment"
        )).firstMatch
        scrollUntilVisible(cancerResearchRow, in: app, maxSwipes: 12)
        assertExists(cancerResearchRow, named: "live Worker transcript ad row with promo/ad span")
        attachSmokeScreenshot(named: "episode_transcript_live_worker_ad_analysis")
    }

    /// The analysis seed without its download, as after Remove Played: the
    /// analysis is current, but nothing it marks can skip the audio that
    /// plays.
    @MainActor
    func testSeededDetachedAdAnalysisOffersDetectAdsAgainScreenshots() throws {
        let app = makeSeededApp(seedsCompletedAdAnalysis: true)
        app.launchEnvironment[Self.seedDetachedAdAnalysisEnvironmentKey] = "1"
        app.launch()

        openSeededNowPlaying(in: app)
        openCurrentEpisodeDetailFromNowPlaying(in: app)
        let makeAdFree = app.buttons["Make Ad-Free"]
        assertExists(makeAdFree, named: "Make Ad-Free")
        assertValue(of: makeAdFree, becomes: "Ad skips unavailable", named: "Make Ad-Free", timeout: 10)
        XCTAssertTrue(makeAdFree.isEnabled, "Make Ad-Free should stay enabled for a detached analysis")
        assertExists(
            elementContaining(label: Self.detachedAdAnalysisCaption, in: app),
            named: "detached analysis caption",
            timeout: 10
        )
        attachSmokeScreenshot(named: "detached_episode_page_caption")

        let actions = app.buttons["Episode Actions"].firstMatch
        assertHittable(actions, named: "Episode Actions menu")
        actions.tap()
        let detectAgain = app.buttons.matching(NSPredicate(
            format: "label == %@ AND identifier != %@",
            "Detect Ads Again",
            "Skip Promos & Ads"
        )).firstMatch
        assertHittable(detectAgain, named: "Detect Ads Again in Episode Actions")
        let detectOnly = app.buttons["Detect Ads Only"].firstMatch
        assertExists(detectOnly, named: "Detect Ads Only in Episode Actions")
        XCTAssertFalse(detectOnly.isEnabled, "Detect Ads Only should stay disabled over a current analysis")
        attachSmokeScreenshot(named: "detached_episode_actions_detect_again")
        dismissContextualMenu(in: app)
    }

    @MainActor
    func testSeededRemovePlayedConfirmationSaysScannedEpisodesLoseSkips() throws {
        let app = makeSeededApp(seedsCompletedDownload: true)
        app.launch()

        openSection("Downloads", in: app)
        assertScreen("Downloads", named: "Downloads navigation bar", in: app)
        let downloadedRow = app.buttons.matching(identifier: Self.seededEpisodeRowIdentifier).firstMatch
        scrollUntilHittable(downloadedRow, in: app)
        downloadedRow.press(forDuration: 1.2)
        let markPlayed = app.buttons["Mark Played"].firstMatch
        assertHittable(markPlayed, named: "Mark Played context action")
        markPlayed.tap()

        let editButton = toolbarButton("Edit", in: "Downloads", of: app)
        assertHittable(editButton, named: "Downloads Edit button")
        editButton.tap()
        let removePlayed = app.buttons["Remove Played"].firstMatch
        assertHittable(removePlayed, named: "Remove Played edit action")
        XCTAssertTrue(removePlayed.isEnabled, "Remove Played should be enabled once the download is played")
        removePlayed.tap()

        let confirmation = app.alerts["Remove played downloads?"]
        assertExists(confirmation, named: "Remove Played confirmation")
        assertExists(
            confirmation.staticTexts.matching(NSPredicate(
                format: "label CONTAINS %@",
                Self.scannedEpisodesRemovalSentence
            )).firstMatch,
            named: "Remove Played confirmation's scanned-episode sentence"
        )
        attachSmokeScreenshot(named: "remove_played_confirmation_scanned_sentence")
        confirmation.buttons["Cancel"].tap()
    }

    @MainActor
    func testSeededWordBoundaryTranscriptHighlightsOnlySponsorWords() throws {
        let app = makeSeededApp(seedsCompletedAdAnalysis: true)
        app.launchEnvironment["OPENCAST_SEED_WORD_BOUNDARY_AD_ANALYSIS"] = "1"
        app.launch()

        openAllPlaylist(in: app)
        let episode = seededEpisodeRow(in: app)
        assertExists(episode, named: "seeded word-boundary episode")
        episode.press(forDuration: 1.2)
        assertExists(app.buttons["Ads Detected"], named: "accepted saved v3 analysis")
        app.buttons["Go to Episode"].tap()
        let readTranscript = app.buttons["Read Transcript"]
        scrollUntilHittable(readTranscript, in: app)
        readTranscript.tap()

        let mixedRow = app.buttons["This row is brought to you by Seed Sponsor. The show resumes."]
        assertExists(mixedRow, named: "offline mixed sponsor/show row")
        let partialHighlight = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", "Partially skipped advertisement"),
            object: mixedRow
        )
        XCTAssertEqual(XCTWaiter.wait(for: [partialHighlight], timeout: 5), .completed)
        XCTAssertFalse((mixedRow.value as? String ?? "").contains("Sponsor segment"))
        attachSmokeScreenshot(named: "word_boundary_seeded_mixed_row")
    }

    @MainActor
    func testOptInLiveWorkerWordBoundaryTranscriptScreenshot() throws {
        let transcriptPath = try requireArtifactPath(
            environmentKey: Self.liveAdAnalysisTranscriptPathEnvironmentKey
        )
        let responsePath = try requireArtifactPath(
            environmentKey: Self.liveAdAnalysisResponsePathEnvironmentKey
        )
        let app = makeSeededApp(seedsTranscriptionModel: true)
        app.launchEnvironment[Self.liveAdAnalysisTranscriptPathEnvironmentKey] = transcriptPath
        app.launchEnvironment[Self.liveAdAnalysisResponsePathEnvironmentKey] = responsePath
        app.launch()

        openAllPlaylist(in: app)
        // The artifact seed has a fixed display title but retains the supplied
        // transcript's real episode ID. Do not assume the old fixture's ID.
        let episode = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "episode-row-",
            "The Audio Illusion That Proves We Don't Experience Reality"
        )).firstMatch
        scrollUntilExists(episode, in: app, maxSwipes: 3)
        assertExists(episode, named: "saved word-boundary episode")
        episode.press(forDuration: 1.2)
        // The artifact seed saves a current analysis but no download, so the
        // analysis is detached: the menu offers Detect Ads Again.
        assertExists(app.buttons["Detect Ads Again"], named: "accepted saved v3 analysis without its download")
        let details = app.buttons["Go to Episode"]
        assertExists(details, named: "saved word-boundary episode details action")
        details.tap()

        let readTranscript = app.buttons["Read Transcript"]
        scrollUntilHittable(readTranscript, in: app)
        readTranscript.tap()
        assertExists(app.staticTexts["Transcript"], named: "Transcript route title")

        let mixedRow = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@",
            "President Trump spoke"
        )).firstMatch
        scrollUntilVisible(mixedRow, in: app, maxSwipes: 12)
        assertExists(mixedRow, named: "mixed sponsor/news row")
        let partialHighlight = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", "Partially skipped advertisement"),
            object: mixedRow
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [partialHighlight], timeout: 5), .completed,
            "The saved analysis must resolve against the loaded transcript before highlighting this mixed row"
        )
        XCTAssertFalse((mixedRow.value as? String ?? "").contains("Sponsor segment"))
        attachSmokeScreenshot(named: "word_boundary_upfirst_mixed_row")
    }

    @MainActor
    func testSeededStaleAdAnalysisDoesNotAnnotateTranscriptRows() throws {
        let app = makeSeededApp(
            seedsCompletedDownload: true,
            seedsTranscriptionModel: true,
            seedsCompletedTranscript: true,
            seedsStaleAdAnalysis: true
        )
        app.launch()

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()
        assertNowPlayingOverlay(in: app)
        openCurrentEpisodeDetailFromNowPlaying(in: app)

        let viewTranscriptButton = app.buttons["Read Transcript"]
        scrollUntilHittable(viewTranscriptButton, in: app)
        viewTranscriptButton.tap()

        assertExists(app.staticTexts["Transcript"], named: "Transcript route title")
        assertExists(app.staticTexts["Outdated — run again"], named: "stale promo/ad analysis banner")
        let sponsorRow = app.buttons["This row is brought to you by Seed Sponsor."]
        assertExists(sponsorRow, named: "seeded sponsor transcript line")
        XCTAssertFalse(
            ((sponsorRow.value as? String) ?? "").contains("Sponsor segment"),
            "A stale analysis must not annotate transcript rows"
        )
        attachSmokeScreenshot(named: "episode_transcript_stale_ad_analysis_no_badges")

        openTranscriptOptionsMenu(in: app)
        assertExists(app.buttons["Detect Ads"], named: "Analyze action for a stale analysis")
        assertDoesNotExist(app.buttons["Detect Ads Again"], named: "Reanalyze action for a stale analysis", timeout: 1)
        let deleteAnalysisButton = app.buttons["Delete Ad Analysis"]
        assertExists(deleteAnalysisButton, named: "Delete stale promo/ad analysis")

        deleteAnalysisButton.tap()

        // Backstop-only budget: the wait returns the moment the banner
        // clears, but the delete's save→reload propagation can exceed 5s
        // under full-suite clone load (observed once during closeout
        // lane; green in isolation).
        XCTAssertTrue(
            app.staticTexts["Outdated — run again"].absentOrWait(timeout: 15),
            "The stale banner should clear after deleting the analysis."
        )
        openTranscriptOptionsMenu(in: app)
        let analyzeItem = app.buttons["Detect Ads"]
        assertExists(analyzeItem, named: "Analyze action after deleting stale analysis")
        XCTAssertTrue(analyzeItem.isEnabled, "Analyze should be offered after deleting the analysis")
        assertDoesNotExist(app.buttons["Delete Ad Analysis"], named: "Delete action after deleting stale analysis", timeout: 1)
        dismissTranscriptOptionsMenu(in: app)
        assertExists(app.buttons["This row is brought to you by Seed Sponsor."], named: "transcript line after deleting stale promo/ad analysis")
    }

    @MainActor
    func testSeededTranscriptOffersAnalyzeWithoutAKey() throws {
        let app = makeSeededApp(
            seedsCompletedDownload: true,
            seedsTranscriptionModel: true,
            seedsCompletedTranscript: true
        )
        app.launch()

        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()
        assertNowPlayingOverlay(in: app)
        openCurrentEpisodeDetailFromNowPlaying(in: app)

        let viewTranscriptButton = app.buttons["Read Transcript"]
        scrollUntilHittable(viewTranscriptButton, in: app)
        viewTranscriptButton.tap()

        // The route (a key, the free analyses, or the key screen) is decided
        // when the run starts, so Analyze is always offered.
        assertExists(app.staticTexts["Transcript"], named: "Transcript route title")
        openTranscriptOptionsMenu(in: app)
        let analyzeItem = app.buttons["Detect Ads"]
        assertExists(analyzeItem, named: "Analyze action in transcript menu")
        XCTAssertTrue(analyzeItem.isEnabled, "Analyze should be offered without a key")
        assertDoesNotExist(app.buttons["Detect Ads Again"], named: "Reanalyze action before any analysis", timeout: 1)
        dismissTranscriptOptionsMenu(in: app)
    }

    @MainActor
    func testSettingsClearAutomaticCachesAndDeleteDownloadsStaySeparate() throws {
        let app = makeSeededApp(seedsCompletedDownload: true)
        app.launch()

        openSettingsScreen("Storage", in: app)

        let downloadsRow = app.buttons["Settings Row Downloads"]
        scrollUntilHittable(downloadsRow, in: app)
        assertExists(app.staticTexts["Feed Cache"], named: "Feed Cache row before cache clear")
        assertExists(app.staticTexts["Artwork Cache"], named: "Artwork Cache row before cache clear")
        assertExists(elementContaining(label: "1 episode,", in: app), named: "Downloads summary before cache clear")

        let clearCachesButton = app.buttons["Clear Automatic Caches"].firstMatch
        scrollUntilHittable(clearCachesButton, in: app)
        clearCachesButton.tap()
        app.buttons["Clear Automatic Caches"].firstMatch.tap()

        assertExists(elementContaining(label: "1 episode,", in: app), named: "Downloads summary after cache clear")

        // Delete All lives in Download Settings, in the Downloads tab.
        downloadsRow.tap()
        assertScreen("Download Settings", named: "Download Settings from Storage", in: app)
        let deleteAllDownloadsButton = app.buttons["Delete All Downloads"]
        scrollUntilHittable(deleteAllDownloadsButton, in: app)
        deleteAllDownloadsButton.tap()
        app.buttons["Delete Downloads"].tap()
        assertDoesNotExist(deleteAllDownloadsButton, named: "Delete All Downloads after deleting downloads", timeout: 5)

        openSettings(in: app)
        assertScreen("Storage", named: "Storage kept in the Settings tab", in: app)
        assertExists(elementContaining(label: "None", in: app), named: "Downloads summary after deleting downloads")
        assertExists(app.staticTexts["Feed Cache"], named: "Feed Cache row after deleting downloads")
        assertExists(app.staticTexts["Artwork Cache"], named: "Artwork Cache row after deleting downloads")
    }

    @MainActor
    func testSeededEpisodeDetailRedesignScreenshotMatrix() throws {
        let darkApp = makeSeededApp(
            seedsCompletedDownload: true,
            seedsTranscriptionModel: true,
            seedsCompletedTranscript: true,
            seedsCompletedAdAnalysis: true
        )
        darkApp.launch()
        openSeededEpisodeDetail(in: darkApp)
        assertExists(episodePlaybackControl(in: darkApp), named: "episode playback control")
        assertExists(darkApp.buttons["Downloaded"], named: "Downloaded action button")
        assertExists(
            elementContaining(label: "ad segment", in: darkApp),
            named: "ad-span timeline caption"
        )
        assertExists(darkApp.buttons["Read Transcript"], named: "transcript entry card")
        attachSmokeScreenshot(named: "episode_detail_full_pipeline_dark")

        let scrollStart = darkApp.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let scrollEnd = darkApp.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        scrollStart.press(forDuration: 0.05, thenDragTo: scrollEnd)
        assertExists(darkApp.staticTexts["Show Notes"], named: "show notes heading after scroll")
        attachSmokeScreenshot(named: "episode_detail_show_notes_dark")
        darkApp.terminate()

        let lightApp = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true,
            seedsCompletedDownload: true,
            seedsTranscriptionModel: true,
            seedsCompletedTranscript: true,
            seedsCompletedAdAnalysis: true
        )
        lightApp.launch()
        openSeededEpisodeDetail(in: lightApp)
        assertExists(episodePlaybackControl(in: lightApp), named: "episode playback control (light)")
        attachSmokeScreenshot(named: "episode_detail_full_pipeline_light")
        lightApp.terminate()

        let longNotesApp = makeSeededApp(
            forcesDarkMode: false,
            forcesLightMode: true,
            seedsEpisodeProgress: true,
            seedsLongShowNotes: true
        )
        longNotesApp.launch()
        openSeededEpisodeDetail(in: longNotesApp)
        assertExists(episodePlaybackControl(in: longNotesApp), named: "episode playback control (long notes)")
        for _ in 0..<4 {
            let start = longNotesApp.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            let end = longNotesApp.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        attachSmokeScreenshot(named: "episode_detail_long_show_notes_bottom_light")
    }

    @MainActor
    func testEpisodeDetailSupportsAccessibilityDynamicType() throws {
        let app = makeSeededApp(
            preferredContentSizeCategoryName: "UICTContentSizeCategoryAccessibilityXXXL"
        )
        app.launch()
        openSeededEpisodeDetail(in: app)

        assertExists(episodePlaybackControl(in: app), named: "episode playback control at AX size")
        assertExists(app.buttons["Download"], named: "Download button at AX size")
        assertExists(app.buttons["Make Ad-Free"], named: "Make Ad-Free button at AX size")
        // Detail is pushed from the show's page, so Back carries the same label.
        let navigationBarBottom = app.navigationBars.firstMatch.frame.maxY
        let showLink = app.buttons.matching(NSPredicate(format: "label == %@", "UI Test Show"))
            .allElementsBoundByIndex
            .first { $0.frame.minY >= navigationBarBottom } ?? app.buttons["UI Test Show"]
        assertHittable(showLink, named: "episode show link at AX size")
        XCTAssertGreaterThanOrEqual(showLink.frame.width, 44)
        XCTAssertGreaterThanOrEqual(showLink.frame.height, 44)
        attachSmokeScreenshot(named: "episode_detail_dynamic_type_ax")
        showLink.tap()
        assertExists(
            app.descendants(matching: .any)["Podcast Hero Header"],
            named: "show detail from AX-sized episode link"
        )
    }

    @MainActor
    func testSeededFailedDownloadShowsPipelineCardRetry() throws {
        let app = makeSeededApp(seedsFailedDownload: true)
        app.launch()
        openSeededEpisodeDetail(in: app)

        assertExists(app.staticTexts["Download didn't finish"], named: "failed download pipeline card title")
        assertExists(
            elementContaining(label: "The download couldn't finish.", in: app),
            named: "failed download friendly message"
        )
        assertExists(app.buttons["Retry"], named: "pipeline card Retry action")
        attachSmokeScreenshot(named: "episode_detail_failed_download")
    }

    @MainActor
    func testEpisodeActionsMarkPlayedAndClearProgress() throws {
        let progressApp = makeSeededApp(seedsEpisodeProgress: true)
        progressApp.launch()
        openSeededEpisodeDetail(in: progressApp)

        progressApp.buttons["Episode Actions"].tap()
        progressApp.buttons["Clear Progress"].tap()
        let clearProgressConfirmation = progressApp.sheets.buttons["Clear Progress"].firstMatch
        assertExists(clearProgressConfirmation, named: "Clear Progress confirmation")
        clearProgressConfirmation.tap()
        assertDoesNotExist(progressApp.staticTexts["2m left"], named: "remaining time after Clear Progress", timeout: 5)
        assertExists(
            episodePlaybackControl(in: progressApp),
            named: "episode playback control after Clear Progress"
        )

        let markPlayedApp = makeSeededApp()
        markPlayedApp.launch()
        openSeededEpisodeDetail(in: markPlayedApp)

        markPlayedApp.buttons["Episode Actions"].tap()
        let markPlayedButton = markPlayedApp.buttons["Mark Played"]
        assertExists(markPlayedButton, named: "Mark Played action")
        XCTAssertTrue(markPlayedButton.isEnabled, "Mark Played should be enabled for an unplayed episode")
        markPlayedButton.tap()
        assertDoesNotExist(markPlayedButton, named: "Mark Played once the menu closes", timeout: 5)
        assertExists(
            elementContaining(label: "Played", in: markPlayedApp),
            named: "Played chip after Mark Played",
            timeout: 10
        )
    }

    @MainActor
    func testNowPlayingVoiceBoostCanToggleWithScreenshots() throws {
        let app = makeSeededApp(seedsPerEpisodeVoiceBoost: true)
        app.launch()

        openSeededNowPlaying(in: app)
        app.buttons["Audio"].tap()

        let voiceBoostToggle = app.switches["Voice Boost"]
        assertExists(voiceBoostToggle, named: "Voice Boost Audio sheet toggle")
        assertToggle(voiceBoostToggle, isOn: true)
        attachSmokeScreenshot(named: "now_playing_voice_boost_on")

        tapToggle(voiceBoostToggle, to: false)
        attachSmokeScreenshot(named: "now_playing_voice_boost_off")

        tapToggle(voiceBoostToggle, to: true)
    }

    @MainActor
    func testVoiceBoostDiagnosticsSectionCanBeShownForManualDeviceRuns() throws {
        #if !DEBUG
        throw XCTSkip("Voice Boost diagnostics section is Debug-only.")
        #else
        let app = makeSeededApp()
        app.launchArguments.append("--opencast-capture-voiceboost-diagnostics")
        app.launchEnvironment["OPENCAST_CAPTURE_VOICEBOOST_DIAGNOSTICS"] = "1"
        app.launch()

        openSettingsScreen("Diagnostics", in: app)

        let runDeviceProbeButton = app.buttons["Run Device Probe"]
        scrollUntilHittable(runDeviceProbeButton, in: app)
        assertExists(runDeviceProbeButton, named: "Run Device Probe button")
        assertExists(app.staticTexts["Last Device Probe"], named: "Last Device Probe diagnostics row")
        assertExists(
            diagnosticsRow(in: app, title: "Last Device Probe", value: "Not Run"),
            named: "initial Last Device Probe value"
        )
        // The section sits below the repair and refresh-log sections on the
        // Diagnostics screen, so the lower rows realize only once scrolled.
        let deviceProbeReportRow = app.staticTexts["Device Probe Report"]
        scrollUntilExists(deviceProbeReportRow, in: app)
        assertExists(deviceProbeReportRow, named: "Device Probe Report diagnostics row")
        assertExists(
            diagnosticsRow(in: app, title: "Device Probe Report", value: "Not Written"),
            named: "initial Device Probe Report value"
        )
        let deviceProbeAppStateRow = app.staticTexts["Device Probe App State"]
        scrollUntilExists(deviceProbeAppStateRow, in: app)
        assertExists(deviceProbeAppStateRow, named: "Device Probe App State diagnostics row")

        let processedFramesRow = app.staticTexts["Processed Frames"]
        scrollUntilExists(processedFramesRow, in: app)
        let processCallbacksRow = app.staticTexts["Process Callbacks"]
        scrollUntilExists(processCallbacksRow, in: app)
        assertExists(processCallbacksRow, named: "Process Callbacks diagnostics row")
        let maxCallbackRow = app.staticTexts["Max Callback ns"]
        scrollUntilExists(maxCallbackRow, in: app)
        assertExists(maxCallbackRow, named: "Max Callback diagnostics row")
        let playbackStateRow = app.staticTexts["Playback State"]
        scrollUntilExists(playbackStateRow, in: app)
        attachSmokeScreenshot(named: "settings_voice_boost_diagnostics")
        #endif
    }

    @MainActor
    func testOptInVoiceBoostSettingsDeviceProbeCanRunFromForeground() throws {
        #if !DEBUG
        throw XCTSkip("Voice Boost diagnostics section is Debug-only.")
        #else
        #if !OPENCAST_RUN_SETTINGS_VOICEBOOST_PROBE_UI_TESTS
        let shouldRunSettingsProbe = ProcessInfo.processInfo.environment["OPENCAST_RUN_SETTINGS_VOICEBOOST_PROBE_UI_TESTS"] == "1"
            || FileManager.default.fileExists(atPath: "/tmp/opencast-run-settings-voiceboost-probe-ui-tests")
        guard shouldRunSettingsProbe else {
            throw XCTSkip("Set OPENCAST_RUN_SETTINGS_VOICEBOOST_PROBE_UI_TESTS=1 or create /tmp/opencast-run-settings-voiceboost-probe-ui-tests to run the live Settings Voice Boost device-probe UI test.")
        }
        #endif

        let app = makeSeededApp()
        app.launchArguments.append("--opencast-capture-voiceboost-diagnostics")
        app.launchEnvironment["OPENCAST_CAPTURE_VOICEBOOST_DIAGNOSTICS"] = "1"
        app.launch()

        openSettingsScreen("Diagnostics", in: app)

        let runDeviceProbeButton = app.buttons["Run Device Probe"]
        scrollUntilHittable(runDeviceProbeButton, in: app)
        assertExists(runDeviceProbeButton, named: "Run Device Probe button")
        runDeviceProbeButton.tap()

        assertExists(app.staticTexts["Running Device Probe"], named: "Running Device Probe progress", timeout: 5)
        let passedResult = diagnosticsRow(in: app, title: "Last Device Probe", value: "settings: passed")
        if !passedResult.existsOrWait(timeout: 90) {
            let timedOutExists = diagnosticsRow(in: app, title: "Last Device Probe", value: "settings: timedOut").exists
            let failedExists = diagnosticsRow(in: app, title: "Last Device Probe", value: "settings: failed").exists
            XCTFail("Expected Settings Voice Boost device probe to pass; timedOut=\(timedOutExists), failed=\(failedExists)")
        }
        assertExists(
            diagnosticsRow(in: app, title: "Device Probe Report", value: "Report Written"),
            named: "written Device Probe report status"
        )
        assertExists(app.staticTexts["Device Probe App State"], named: "Device Probe App State diagnostics row")
        attachSmokeScreenshot(named: "settings_voice_boost_device_probe_passed")
        #endif
    }

    @MainActor
    func testOptInRestIsScienceRemoteFeedCanPlayFromAppUI() throws {
        let shouldRunRemoteProbe = ProcessInfo.processInfo.environment["OPENCAST_RUN_REMOTE_VOICEBOOST_UI_TESTS"] == "1"
            || FileManager.default.fileExists(atPath: "/tmp/opencast-run-remote-voiceboost-ui-tests")
        guard shouldRunRemoteProbe else {
            throw XCTSkip("Set OPENCAST_RUN_REMOTE_VOICEBOOST_UI_TESTS=1 or create /tmp/opencast-run-remote-voiceboost-ui-tests to run the live The Rest Is Science playback probe.")
        }

        let app = XCUIApplication()
        app.launchArguments += [
            "--opencast-ui-testing",
            "--opencast-force-dark-mode"
        ]
        app.launchEnvironment["OPENCAST_UI_TESTING"] = "1"
        app.launchEnvironment["OPENCAST_FORCE_DARK_MODE"] = "1"
        app.launchEnvironment["OPENCAST_DEFAULT_FEED_URL"] = "https://feeds.megaphone.fm/GLT6907573392"
        app.launchEnvironment["OPENCAST_CAPTURE_VOICEBOOST_DIAGNOSTICS"] = "1"
        app.launch()

        openLibrary(in: app)
        openAddByFeedURL(in: app)
        subscribeInAddByFeedURL(in: app)
        goToShowFromAddByFeedURL(in: app)

        assertScreen("The Rest Is Science", named: "The Rest Is Science show page", in: app, timeout: 30)
        openAllPlaylist(in: app)

        let firstEpisode = restIsScienceFirstEpisode(in: app)
        assertExists(firstEpisode, named: "The Rest Is Science inbox episode", timeout: 30)
        firstEpisode.tap()

        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control", timeout: 20)
        var processedFrames = waitForVoiceBoostProcessedFrames(in: app, minProcessedFrames: 1, timeout: 40)

        let pauseButton = nowPlayingOverlay(in: app).buttons["Pause"].firstMatch
        assertExists(pauseButton, named: "Pause button", timeout: 20)
        pauseButton.tap()
        let playButton = nowPlayingOverlay(in: app).buttons["Play"].firstMatch
        assertExists(playButton, named: "Play button after pausing", timeout: 10)
        playButton.tap()
        processedFrames = waitForVoiceBoostProcessedFrames(
            in: app,
            minProcessedFrames: processedFrames + 1,
            timeout: 30
        )

        app.buttons["Skip Forward 30 Seconds"].tap()
        processedFrames = waitForVoiceBoostProcessedFrames(
            in: app,
            minProcessedFrames: processedFrames + 1,
            timeout: 30
        )

        app.buttons["Skip Back 15 Seconds"].tap()
        processedFrames = waitForVoiceBoostProcessedFrames(
            in: app,
            minProcessedFrames: processedFrames + 1,
            timeout: 30
        )

        let progress = playbackProgress(in: app)
        let scrubStart = progress.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.5))
        let scrubEnd = progress.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.5))
        scrubStart.press(forDuration: 0.08, thenDragTo: scrubEnd)
        processedFrames = waitForVoiceBoostProcessedFrames(
            in: app,
            minProcessedFrames: processedFrames + 1,
            timeout: 40
        )

        let audioButton = app.buttons["Audio"]
        assertExists(audioButton, named: "Audio control")
        audioButton.tap()
        let fasterSpeedButton = audioSheetSpeedButton("Increment", in: app)
        assertExists(fasterSpeedButton, named: "faster speed step")
        fasterSpeedButton.tap()
        assertValue(of: audioButton, becomes: "1.25x", named: "Audio control after one faster step")
        toolbarButton("Done", in: "Audio", of: app).tap()
        processedFrames = waitForVoiceBoostProcessedFrames(
            in: app,
            minProcessedFrames: processedFrames + 1,
            timeout: 30
        )

        audioButton.tap()
        let sleepTimerRow = app.buttons["audio-sleep-timer-row"]
        assertExists(sleepTimerRow, named: "Sleep Timer row in the Audio sheet")
        sleepTimerRow.tap()
        let fifteenMinuteSleepButton = app.buttons["15 Minutes"]
        assertExists(fifteenMinuteSleepButton, named: "15 Minutes sleep timer option")
        fifteenMinuteSleepButton.tap()
        assertElementValueNotEqual(sleepTimerRow, "Off", named: "armed Sleep Timer row")
        toolbarButton("Done", in: "Audio", of: app).tap()
        processedFrames = waitForVoiceBoostProcessedFrames(
            in: app,
            minProcessedFrames: processedFrames + 1,
            timeout: 30
        )

        XCUIDevice.shared.press(.home)
        RunLoop.current.run(until: Date.now.addingTimeInterval(2))
        app.activate()
        if !nowPlayingOverlay(in: app).existsOrWait(timeout: 5) {
            let miniPlayer = app.buttons["Open Now Playing"]
            assertExists(miniPlayer, named: "mini-player after foregrounding", timeout: 10)
            miniPlayer.tap()
        }
        assertNowPlayingOverlay(in: app)
        _ = waitForVoiceBoostProcessedFrames(
            in: app,
            minProcessedFrames: processedFrames + 1,
            timeout: 40
        )

        attachSmokeScreenshot(named: "american_prestige_remote_playback")
    }

    @MainActor
    func testOptInThisAmericanLifeFallbackDismissesOnboarding() throws {
        try requireThisAmericanLifeReviewerPathProbe()

        let app = makeOnboardingApp(forcesDarkMode: false)
        app.launch()

        assertExists(app.staticTexts["Welcome to Unspliced!"], named: "clean onboarding welcome", timeout: 20)
        app.buttons["Continue"].tap()
        assertExists(app.buttons["Skip"], named: "Skip OPML onboarding action")
        app.buttons["Skip"].tap()
        assertExists(app.staticTexts["Find Podcasts"], named: "Find Podcasts onboarding screen")

        app.buttons["Continue"].tap()
        assertExists(app.staticTexts["New Episode Alerts"], named: "notification onboarding screen")
        app.buttons["Done"].tap()
        let addThisAmericanLife = app.buttons["Add This American Life"]
        assertExists(addThisAmericanLife, named: "This American Life fallback confirmation", timeout: 10)
        addThisAmericanLife.tap()
        XCTAssertTrue(
            app.staticTexts["Find Podcasts"].absentOrWait(timeout: 90),
            "Onboarding should dismiss after accepting the This American Life fallback."
        )

        openLibrary(in: app)
        assertExists(app.staticTexts["This American Life"], named: "This American Life library subscription", timeout: 90)
        openAllPlaylist(in: app)
        assertExists(
            thisAmericanLifeEpisodeRow(in: app),
            named: "This American Life inbox episode",
            timeout: 90
        )
    }

    @MainActor
    func testOptInThisAmericanLifeCleanReviewerPath() throws {
        try requireThisAmericanLifeReviewerPathProbe()

        let app = makeOnboardingApp(forcesDarkMode: false)
        app.launch()

        assertExists(app.staticTexts["Welcome to Unspliced!"], named: "clean onboarding welcome", timeout: 20)
        app.buttons["Continue"].tap()
        assertExists(app.buttons["Skip"], named: "Skip OPML onboarding action")
        app.buttons["Skip"].tap()
        assertExists(app.staticTexts["Find Podcasts"], named: "Find Podcasts onboarding screen")
        assertExists(app.textFields["Podcast name or feed URL"], named: "onboarding podcast search field")
        assertExists(app.buttons["This American Life, This American Life"], named: "This American Life sample suggestion row")

        app.buttons["Continue"].tap()
        assertExists(app.staticTexts["New Episode Alerts"], named: "notification onboarding screen")
        app.buttons["Done"].tap()
        let addThisAmericanLife = app.buttons["Add This American Life"]
        assertExists(addThisAmericanLife, named: "This American Life fallback confirmation", timeout: 10)
        addThisAmericanLife.tap()
        XCTAssertTrue(
            app.staticTexts["Find Podcasts"].absentOrWait(timeout: 90),
            "Onboarding should dismiss after accepting the This American Life fallback."
        )

        openLibrary(in: app)
        assertExists(app.staticTexts["This American Life"], named: "This American Life library subscription", timeout: 90)
        openAllPlaylist(in: app)
        let inboxEpisode = thisAmericanLifeEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "This American Life inbox episode", timeout: 90)
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control", timeout: 30)
        openCurrentEpisodeDetailFromNowPlaying(in: app)

        assertExists(episodePlaybackControl(in: app), named: "episode playback control", timeout: 20)
        let miniPlayer = app.buttons["Open Now Playing"]
        assertExists(miniPlayer, named: "mini-player from episode detail", timeout: 20)
        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control after reopening player", timeout: 30)

        let pauseButton = nowPlayingOverlay(in: app).buttons["Pause"].firstMatch
        assertExists(pauseButton, named: "Pause button", timeout: 30)
        pauseButton.tap()
        let playButton = nowPlayingOverlay(in: app).buttons["Play"].firstMatch
        assertExists(playButton, named: "Play button after pausing", timeout: 10)
        playButton.tap()
        assertExists(nowPlayingOverlay(in: app).buttons["Pause"].firstMatch, named: "Pause button after resuming", timeout: 30)

        let progress = playbackProgress(in: app)
        let scrubStart = progress.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.5))
        let scrubEnd = progress.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.5))
        scrubStart.press(forDuration: 0.08, thenDragTo: scrubEnd)

        let pauseAfterScrubButton = nowPlayingOverlay(in: app).buttons["Pause"].firstMatch
        if pauseAfterScrubButton.existsOrWait(timeout: 5) {
            pauseAfterScrubButton.tap()
        }
        RunLoop.current.run(until: Date.now.addingTimeInterval(2))

        app.terminate()
        app.launch()

        if !nowPlayingOverlay(in: app).existsOrWait(timeout: 5) {
            let miniPlayer = app.buttons["Open Now Playing"]
            assertExists(miniPlayer, named: "mini-player after relaunch", timeout: 20)
            miniPlayer.tap()
        }
        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control after relaunch", timeout: 20)
        dismissNowPlayingOverlay(in: app)

        openSettingsScreen("Import & Export", in: app)
        assertExists(app.buttons["Export Subscriptions"], named: "OPML Export Subscriptions action", timeout: 10)
    }

    @MainActor
    func testOptInThisAmericanLifeRapidScrubVisualProbe() throws {
        try requireThisAmericanLifeReviewerPathProbe()

        let app = makeOnboardingApp(forcesDarkMode: false)
        app.launch()

        assertExists(app.staticTexts["Welcome to Unspliced!"], named: "clean onboarding welcome", timeout: 20)
        app.buttons["Continue"].tap()
        assertExists(app.buttons["Skip"], named: "Skip OPML onboarding action")
        app.buttons["Skip"].tap()
        assertExists(app.staticTexts["Find Podcasts"], named: "Find Podcasts onboarding screen")

        app.buttons["Continue"].tap()
        assertExists(app.staticTexts["New Episode Alerts"], named: "notification onboarding screen")
        app.buttons["Done"].tap()
        let addThisAmericanLife = app.buttons["Add This American Life"]
        assertExists(addThisAmericanLife, named: "This American Life fallback confirmation", timeout: 10)
        addThisAmericanLife.tap()
        XCTAssertTrue(
            app.staticTexts["Find Podcasts"].absentOrWait(timeout: 90),
            "Onboarding should dismiss after accepting the This American Life fallback."
        )

        openAllPlaylist(in: app)
        let inboxEpisode = thisAmericanLifeEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "This American Life inbox episode", timeout: 90)
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control", timeout: 30)

        RunLoop.current.run(until: Date.now.addingTimeInterval(3))

        let initialValue = progress.value as? String
        let offsets: [(CGFloat, CGFloat)] = [
            (0.03, 0.84),
            (0.84, 0.16),
            (0.16, 0.80),
            (0.80, 0.24),
            (0.24, 0.72)
        ]
        for (start, end) in offsets {
            let startCoordinate = progress.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.5))
            let endCoordinate = progress.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.5))
            startCoordinate.press(forDuration: 0.12, thenDragTo: endCoordinate)
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.35))
        }

        let scrubbed = NSPredicate { object, _ in
            guard let element = object as? XCUIElement,
                  let value = element.value as? String else {
                return false
            }

            return value != initialValue && !value.hasPrefix("0:00 elapsed")
        }
        let expectation = XCTNSPredicateExpectation(predicate: scrubbed, object: progress)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 4), .completed)

        RunLoop.current.run(until: Date.now.addingTimeInterval(4))
        attachSmokeScreenshot(named: "tal_rapid_scrub_visual_probe")
    }

    @MainActor
    func testSeededLightNowPlayingScreenshot() throws {
        let app = makeSeededApp(forcesDarkMode: false, forcesLightMode: true)
        app.launch()

        openAllPlaylist(in: app)

        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.tap()

        assertNowPlayingOverlay(in: app)
        assertExists(playbackProgress(in: app), named: "Playback Progress control")
        assertPlayerUtilityControlsExist(in: app)
        assertPlayerUtilityControlHeightsAreBalanced(in: app)
        attachSmokeScreenshot(named: "now_playing_expanded_light")

        let pauseButton = nowPlayingOverlay(in: app).buttons["Pause"].firstMatch
        if pauseButton.existsOrWait(timeout: 5) {
            pauseButton.tap()
        }
        assertExists(nowPlayingOverlay(in: app).buttons["Play"].firstMatch, named: "Play button after pausing")
        attachSmokeScreenshot(named: "now_playing_expanded_light_paused")
    }

    private static let seededChapterTitles = ["Cold Open", "Main Topic", "Wrap-Up"]

    @MainActor
    func testSeededChaptersPageListsAndSeeksChapters() throws {
        let app = makeSeededApp(seedsChapters: true)
        app.launch()

        openSeededNowPlaying(in: app)

        let currentChapter = app.descendants(matching: .any)["Now Playing Current Chapter"].firstMatch
        assertExists(currentChapter, named: "chapter bar")
        currentChapter.tap()

        assertNowPlayingPage("Chapters", in: app)
        for title in Self.seededChapterTitles {
            assertExists(app.staticTexts[title].firstMatch, named: "chapter row \(title)")
        }
        attachSmokeScreenshot(named: "now_playing_chapters_page")

        app.staticTexts[Self.seededChapterTitles[2]].firstMatch.tap()

        assertCurrentChapter(Self.seededChapterTitles[2], in: app)
        let elapsed = try XCTUnwrap(
            playbackElapsedSeconds(from: playbackProgress(in: app).value as? String ?? "")
        )
        XCTAssertGreaterThanOrEqual(elapsed, 200, "Tapping Wrap-Up should seek to its start")
    }

    @MainActor
    func testSeededChapterBarSkipsBetweenChapters() throws {
        let app = makeSeededApp(seedsChapters: true)
        app.launch()

        openSeededNowPlaying(in: app)
        assertCurrentChapter(Self.seededChapterTitles[0], in: app)

        let overlay = nowPlayingOverlay(in: app)
        let pause = overlay.buttons["Pause"].firstMatch
        assertExists(pause, named: "Pause button")
        pause.tap()
        assertExists(overlay.buttons["Play"].firstMatch, named: "Play button after pausing")

        let next = app.buttons["Next Chapter"].firstMatch
        let previous = app.buttons["Previous Chapter"].firstMatch
        assertExists(next, named: "Next Chapter button")
        assertExists(previous, named: "Previous Chapter button")

        next.tap()
        assertCurrentChapter(Self.seededChapterTitles[1], in: app)
        next.tap()
        assertCurrentChapter(Self.seededChapterTitles[2], in: app)
        XCTAssertFalse(next.isEnabled, "Next Chapter is disabled on the last chapter")

        previous.tap()
        assertCurrentChapter(Self.seededChapterTitles[1], in: app)
        attachSmokeScreenshot(named: "now_playing_chapter_bar")

        overlay.buttons["Skip Forward 15 Seconds"].firstMatch.tap()
        previous.tap()
        assertCurrentChapter(Self.seededChapterTitles[1], in: app)
        let elapsed = try XCTUnwrap(
            playbackElapsedSeconds(from: playbackProgress(in: app).value as? String ?? "")
        )
        XCTAssertEqual(elapsed, 60, accuracy: 1.5, "Previous should restart Main Topic at 1:00")

        app.descendants(matching: .any)["Now Playing Current Chapter"].firstMatch.tap()
        assertNowPlayingPage("Chapters", in: app)
        app.staticTexts[Self.seededChapterTitles[2]].firstMatch.tap()
        assertCurrentChapter(Self.seededChapterTitles[2], in: app)
        assertNowPlayingPage("Chapters", in: app)
    }

    /// With chapters the artwork sits in the pager; dragging down from it
    /// must still close the card.
    @MainActor
    func testSeededNowPlayingWithChaptersDismissesFromArtwork() throws {
        let app = makeSeededApp(seedsChapters: true)
        app.launch()

        openSeededNowPlaying(in: app)
        assertNowPlayingPage("Artwork", in: app)
        dismissNowPlayingOverlay(in: app)
    }

    @MainActor
    func testSeededChapterBarIsHiddenWithoutChapters() throws {
        let app = makeSeededApp()
        app.launch()

        openSeededNowPlaying(in: app)
        assertExists(playbackProgress(in: app), named: "playback progress")

        XCTAssertFalse(
            app.descendants(matching: .any)["Now Playing Current Chapter"].exists,
            "The chapter bar stays hidden without chapters"
        )
        XCTAssertFalse(app.buttons["Next Chapter"].exists, "The chapter bar stays hidden without chapters")
    }

    @MainActor
    private func assertCurrentChapter(
        _ title: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let currentChapter = app.descendants(matching: .any)["Now Playing Current Chapter"].firstMatch
        assertExists(currentChapter, named: "chapter bar", file: file, line: line)
        let showsTitle = NSPredicate(format: "label CONTAINS %@", title)
        let result = XCTWaiter().wait(
            for: [expectation(for: showsTitle, evaluatedWith: currentChapter)],
            timeout: 5
        )
        XCTAssertEqual(
            result,
            .completed,
            "Chapter bar should show \(title), got \(currentChapter.label)",
            file: file,
            line: line
        )
    }

    @MainActor
    func testSeededNowPlayingAirPlayPickerCanOpen() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("AirPlay route-picker presentation is a physical-device check; see docs/simulator-limitations.md.")
        #else
        let app = makeSeededApp()
        app.launch()

        openSeededNowPlaying(in: app)
        let overlay = nowPlayingOverlay(in: app)
        let pauseButton = overlay.buttons["Pause"].firstMatch
        if pauseButton.existsOrWait(timeout: 5) {
            pauseButton.tap()
        }

        let airPlayControl = overlay.buttons["AirPlay"].firstMatch
        assertExists(airPlayControl, named: "AirPlay control")
        let routeValue = (airPlayControl.value as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        XCTAssertFalse(routeValue.isEmpty, "AirPlay control should expose a route before opening the picker")

        airPlayControl.tap()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let routePickerPresented = NSPredicate { _, _ in
            self.routePickerDestinationExists(in: app) || self.routePickerDestinationExists(in: springboard)
        }
        let expectation = XCTNSPredicateExpectation(predicate: routePickerPresented, object: app)
        let result = XCTWaiter.wait(for: [expectation], timeout: 5)
        attachSmokeScreenshot(named: "airplay_route_picker")
        XCTAssertEqual(result, .completed)
        #endif
    }

    @MainActor
    func testSeededNowPlayingAccessibilityXXXLControlsAreReachable() throws {
        let app = makeSeededApp(
            preferredContentSizeCategoryName: "UICTContentSizeCategoryAccessibilityXXXL"
        )
        app.launch()

        openSeededNowPlaying(in: app)
        let overlay = nowPlayingOverlay(in: app)
        assertNowPlayingControlIsReachable(playbackProgress(in: app), named: "Playback Progress control", in: app)

        let pauseButton = overlay.buttons["Pause"].firstMatch
        let playButton = overlay.buttons["Play"].firstMatch
        let playPauseButton = pauseButton.existsOrWait(timeout: 2) ? pauseButton : playButton
        assertNowPlayingControlIsReachable(playPauseButton, named: "Play/Pause control", in: app)

        let skipBackButton = overlay.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Skip Back")
        ).firstMatch
        assertNowPlayingControlIsReachable(skipBackButton, named: "Skip Back control", in: app)

        let skipForwardButton = overlay.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Skip Forward")
        ).firstMatch
        assertNowPlayingControlIsReachable(skipForwardButton, named: "Skip Forward control", in: app)

        assertNowPlayingControlIsReachable(app.buttons["Audio"], named: "Audio control", in: app)
        assertNowPlayingControlIsReachable(app.buttons["AirPlay"], named: "AirPlay control", in: app)
        assertPlayerUtilityControlHeightsAreBalanced(in: app)
        attachSmokeScreenshot(named: "now_playing_expanded_accessibility_xxxl")

        dismissNowPlayingOverlay(in: app)
        let miniPlayer = app.descendants(matching: .any)["mini-player-expanded"].firstMatch
        // Reaching the row at this size scrolled the show page, which tucks
        // the accessory inline; scrolling back up expands it again.
        scrollBackUpUntilExists(miniPlayer, in: app, named: "expanded mini-player at Accessibility XXXL")
        let openPlayer = miniPlayer.buttons["Open Now Playing"]
        assertHittable(openPlayer, named: "mini-player metadata at Accessibility XXXL")
        XCTAssertEqual(openPlayer.value as? String, "Deterministic UI Episode, UI Test Show")
        let transport = miniPlayer.buttons.matching(
            NSPredicate(format: "label IN %@", ["Play", "Pause"])
        ).firstMatch
        assertHittable(transport, named: "mini-player transport at Accessibility XXXL")
        XCTAssertGreaterThanOrEqual(transport.frame.width, 43.99)
        XCTAssertGreaterThanOrEqual(transport.frame.height, 43.99)
        XCTAssertFalse(miniPlayer.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Skip Forward")
        ).firstMatch.exists)
        attachSmokeScreenshot(named: "mini_player_accessibility_xxxl")
    }

    @MainActor
    func testSettingsAppIconPickerSwitchesIconAndRestoresPrimary() throws {
        let app = makeSeededApp(forcesDarkMode: false, forcesLightMode: true)
        app.launch()

        openAppIconScreen(in: app)
        let violetOption = app.buttons["App Icon Option Violet"]
        let emberOption = app.buttons["App Icon Option Ember"]
        assertHittable(violetOption, named: "Violet app icon option")
        // Shared simulators and devices keep the last icon across installs;
        // start from the primary regardless of what an earlier run left.
        if !emberOption.isSelected {
            emberOption.tap()
            dismissAppIconChangeAlertIfPresented(in: app)
            XCTAssertTrue(waitForSelection(of: emberOption), "Ember should be selectable as the starting icon")
        }
        XCTAssertTrue(emberOption.isSelected, "Ember should be the initial app icon selection")
        attachSmokeScreenshot(named: "settings_app_icon_initial")

        XCTAssertFalse(app.segmentedControls["App Icon Style"].exists)

        needsPrimaryAppIconRestore = true
        violetOption.tap()
        attachSmokeScreenshot(named: "settings_app_icon_violet_confirmation")
        dismissAppIconChangeAlertIfPresented(in: app)
        XCTAssertTrue(waitForSelection(of: violetOption), "Violet should be selected after tapping it")
        XCTAssertFalse(emberOption.isSelected, "Ember should no longer be selected")
        attachSmokeScreenshot(named: "settings_app_icon_violet")

        tapBackButton(in: app)
        let appIconRow = app.buttons["Settings Row App Icon"].firstMatch
        XCTAssertTrue(settingsRow(appIconRow, showsValue: "Violet"), "Look & Feel's App Icon row should show Violet")

        app.terminate()
        app.launch()
        openAppIconScreen(in: app)
        XCTAssertTrue(waitForSelection(of: violetOption), "Violet should survive a relaunch")

        emberOption.tap()
        dismissAppIconChangeAlertIfPresented(in: app)
        XCTAssertTrue(waitForSelection(of: emberOption), "Ember should be selected after tapping it")
        needsPrimaryAppIconRestore = false

        tapBackButton(in: app)
        XCTAssertTrue(settingsRow(appIconRow, showsValue: "Ember"), "Look & Feel's App Icon row should return to Ember")
    }

    @MainActor
    func testSettingsAboutShowsGlassHeroAndLinks() throws {
        let app = makeSeededApp(forcesDarkMode: false, forcesLightMode: true)
        app.launch()

        openSettingsScreen("About", expecting: "About", in: app)
        let hero = app.images["About Glass Hero"]
        assertExists(hero, named: "About glass hero")
        XCTAssertEqual(hero.value as? String, "Icon front")
        attachSmokeScreenshot(named: "settings_about_front")

        // Only the RealityKit model turns, so this also proves it loaded; the
        // 2D image shows while the file loads, hence the retries.
        var swipes = 0
        repeat {
            hero.swipeLeft()
            swipes += 1
        } while !waitForHero(hero, valuePrefix: "Engraved back") && swipes < 3
        XCTAssertTrue(waitForHero(hero, valuePrefix: "Engraved back"), "A horizontal swipe should turn the icon to its engraved back")
        XCTAssertFalse(
            app.images["AppIconPreview-Ember"].exists,
            "The 2D stand-in should leave the accessibility tree once the model draws"
        )
        Thread.sleep(forTimeInterval: 1)
        attachSmokeScreenshot(named: "settings_about_back")

        hero.swipeRight()
        XCTAssertTrue(waitForHero(hero, valuePrefix: "Icon front"), "A second swipe should turn the icon back to its front")
        let heroTop = hero.frame.minY
        hero.swipeUp()
        XCTAssertLessThan(hero.frame.minY, heroTop - 50, "A vertical swipe over the icon should scroll About")

        let versionRow = app.buttons["About Version"]
        assertExists(versionRow, named: "About version row")
        XCTAssertNotNil(
            versionRow.label.range(of: #"\d{4}\.\d+\.\d+ \(\d+\)"#, options: .regularExpression),
            "Version row should show the marketing version and build, got \(versionRow.label)"
        )

        // Never taps Rate: it may show the system sheet.
        for identifier in [
            "Settings Row Rate Unspliced",
            "Settings Row Acknowledgements",
            "Help Link siri",
        ] {
            // Links surface as links, the rest as buttons.
            let element = app.descendants(matching: .any)[identifier].firstMatch
            var rowSwipes = 0
            while !(element.exists && element.isHittable), rowSwipes < 4 {
                app.swipeUp()
                rowSwipes += 1
            }
            XCTAssertTrue(element.exists, "\(identifier) should exist on About")
        }
        attachSmokeScreenshot(named: "settings_about_links")

        app.buttons["Settings Row Acknowledgements"].firstMatch.tap()
        let upstreamRow = app.buttons["Acknowledgement Row opencast"].firstMatch
        assertExists(upstreamRow, named: "opencast acknowledgement row")
        upstreamRow.tap()
        assertExists(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Copyright (c) 2026 Connor Larkin")).firstMatch,
            named: "opencast license text"
        )
    }

    @MainActor
    private func waitForHero(_ hero: XCUIElement, valuePrefix: String) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH %@", valuePrefix),
            object: hero
        )
        return XCTWaiter.wait(for: [expectation], timeout: 3) == .completed
    }

    /// LaunchServices confirms an icon change with a system alert owned by
    /// SpringBoard (not the app) and holds the change until it is answered;
    /// an app-scoped query never sees it. Both owners are checked so a
    /// release that drops the alert still passes. The alert's host process
    /// may have to launch first (over 3 s under load), and a tap that lands
    /// while the alert is still settling is dropped without an answer, so OK
    /// is tapped again until the alert goes.
    @MainActor
    private func dismissAppIconChangeAlertIfPresented(in app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date.now.addingTimeInterval(15)
        repeat {
            for alert in [app.alerts.firstMatch, springboard.alerts.firstMatch] where alert.exists {
                let okButton = alert.buttons["OK"]
                let button = okButton.exists ? okButton : alert.buttons.firstMatch
                let dismissalDeadline = Date.now.addingTimeInterval(15)
                repeat {
                    if button.isHittable {
                        button.tap()
                    }
                    if alert.absentOrWait(timeout: 3) {
                        return
                    }
                } while Date.now < dismissalDeadline
                XCTFail("App icon change alert should dismiss")
                return
            }
            _ = springboard.alerts.firstMatch.existsOrWait(timeout: 0.5)
        } while Date.now < deadline
    }

    @MainActor
    private func waitForEnabled(_ element: XCUIElement, _ isEnabled: Bool, timeout: TimeInterval = 5) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == %@", NSNumber(value: isEnabled)),
            object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Rows disable while a change is in flight, so waiting for `enabled`
    /// proves the change completed rather than reading the optimistic state.
    @MainActor
    private func waitForSelection(of element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "selected == true AND enabled == true"),
            object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    /// App Icon lives inside Look & Feel, one push below the Settings hub.
    @MainActor
    private func returnToSettingsHub(in app: XCUIApplication) {
        openSection("Settings", in: app)
        if !app.navigationBars["Settings"].existsOrWait(timeout: 2) {
            openSection("Settings", in: app)
        }
        assertExists(app.navigationBars["Settings"], named: "Settings hub navigation bar")
    }

    @MainActor
    private func openAppIconScreen(in app: XCUIApplication) {
        openSettingsScreen("Look & Feel", in: app)
        let appIconRow = app.buttons["Settings Row App Icon"].firstMatch
        assertHittable(appIconRow, named: "App Icon row in Look & Feel")
        appIconRow.tap()
        assertScreen("App Icon", named: "App Icon screen", in: app)
    }

    @MainActor
    private func settingsRow(_ row: XCUIElement, showsValue value: String, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            if row.exists,
               row.label.contains(value)
               || (row.value as? String)?.contains(value) == true
               || row.staticTexts[value].exists {
                return true
            }
            _ = row.staticTexts[value].existsOrWait(timeout: 0.5)
        } while Date.now < deadline
        return false
    }

    /// Best-effort, assertion-free: runs from teardown after a failure, so it
    /// relaunches a fresh seeded app rather than trusting the test's instance.
    @MainActor
    private static func restorePrimaryAppIcon() {
        let app = XCUIApplication()
        app.launchArguments += [
            "--opencast-ui-testing",
            "--opencast-seed-ui-library",
            "--opencast-force-light-mode"
        ]
        app.launchEnvironment["OPENCAST_UI_TESTING"] = "1"
        app.launchEnvironment["OPENCAST_SEED_UI_LIBRARY"] = "1"
        app.launchEnvironment["OPENCAST_FORCE_LIGHT_MODE"] = "1"
        app.launch()

        let settingsTab = app.tabBars.buttons["Settings"]
        guard settingsTab.existsOrWait(timeout: 10) else {
            return
        }
        settingsTab.tap()
        if !app.navigationBars["Settings"].existsOrWait(timeout: 2) {
            settingsTab.tap()
        }
        let lookAndFeelRow = app.buttons["Settings Row Look & Feel"].firstMatch
        guard lookAndFeelRow.waitForExistence(timeout: 5) else {
            return
        }
        lookAndFeelRow.tap()
        let appIconRow = app.buttons["Settings Row App Icon"].firstMatch
        guard appIconRow.existsOrWait(timeout: 5) else {
            return
        }
        appIconRow.tap()
        let emberOption = app.buttons["App Icon Option Ember"]
        guard emberOption.existsOrWait(timeout: 5), !emberOption.isSelected else {
            return
        }
        emberOption.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for alert in [app.alerts.firstMatch, springboard.alerts.firstMatch] where alert.existsOrWait(timeout: 3) {
            alert.buttons.firstMatch.tap()
            break
        }
        _ = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true AND enabled == true"), object: emberOption)],
            timeout: 10
        )
    }

    // MARK: - Transcript recap (Private Cloud Compute)

    /// Ineligible hardware hides the recap entries rather than disabling
    /// them. Scripted through the seam: the simulator's own eligibility
    /// follows the host Mac (PCC answered from this simulator on
    /// 2026-09-15), so it cannot stand in for an ineligible device.
    @MainActor
    func testSeededTranscriptRecapEntriesHiddenWhenDeviceIneligible() throws {
        let app = makeSeededApp(seedsCompletedTranscript: true, seedsEpisodeProgress: true)
        app.launchArguments.append(Self.transcriptIntelligenceEnableArgument)
        app.launchEnvironment[Self.transcriptIntelligenceAvailabilityEnvironmentKey] = "deviceNotEligible"
        app.launch()

        openSeededTranscriptRouteFromAllPlaylist(in: app)
        openTranscriptOptionsMenu(in: app)
        assertExists(app.buttons["Share Transcript"], named: "transcript options menu content")
        assertDoesNotExist(app.buttons[Self.recapLastFiveMinutesTitle], named: "recap entry on ineligible hardware")
        assertDoesNotExist(app.buttons[Self.recapSoFarTitle], named: "recap-so-far entry on ineligible hardware")
        attachSmokeScreenshot(named: "transcript_recap_entries_hidden")
    }

    /// Opt-in real Private Cloud Compute round trip from the simulator
    /// (`TEST_RUNNER_OPENCAST_PCC_E2E=1`): eligibility follows the host Mac,
    /// so this is a local smoke, never a gate.
    @MainActor
    func testSeededTranscriptRecapFromPrivateCloudComputeOnSimulator() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["OPENCAST_PCC_E2E"] == "1" || environment["TEST_RUNNER_OPENCAST_PCC_E2E"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_OPENCAST_PCC_E2E=1 to run the real PCC recap smoke.")
        }
        let app = makeSeededApp(seedsCompletedTranscript: true, seedsEpisodeProgress: true)
        app.launchArguments.append(Self.transcriptIntelligenceEnableArgument)
        app.launch()

        openSeededTranscriptRouteFromAllPlaylist(in: app)
        openTranscriptOptionsMenu(in: app)
        let recap = app.buttons[Self.recapLastFiveMinutesTitle]
        assertExists(recap, named: "recap entry with the host's Apple Intelligence")
        recap.tap()
        assertScreen("Recap", named: "recap sheet", in: app)
        let continueButton = app.buttons["Continue"].firstMatch
        if continueButton.existsOrWait(timeout: 5) {
            continueButton.tap()
        }
        let list = app.descendants(matching: .any).matching(identifier: "Transcript Recap List").firstMatch
        assertExists(list, named: "recap from Private Cloud Compute", timeout: 120)
        attachSmokeScreenshot(named: "transcript_recap_pcc_simulator")
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "transcript_recap_pcc_simulator_hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Play from")).firstMatch
        assertExists(chip, named: "citation chip from a real recap")
    }

    /// Visible but unavailable: with Apple Intelligence scripted off the
    /// entries render, and the sheet explains instead of requesting.
    @MainActor
    func testSeededTranscriptRecapShowsUnavailableStateWhenAppleIntelligenceOff() throws {
        let app = makeSeededApp(seedsCompletedTranscript: true, seedsEpisodeProgress: true)
        app.launchArguments.append(Self.transcriptIntelligenceEnableArgument)
        app.launchEnvironment[Self.transcriptIntelligenceAvailabilityEnvironmentKey] = "appleIntelligenceNotEnabled"
        app.launch()

        openSeededTranscriptRouteFromAllPlaylist(in: app)
        openTranscriptOptionsMenu(in: app)
        let recap = app.buttons[Self.recapLastFiveMinutesTitle]
        assertExists(recap, named: "recap entry with Apple Intelligence off")
        assertDoesNotExist(app.buttons[Self.recapSoFarTitle], named: "recap-so-far entry below fifteen minutes")
        recap.tap()

        assertScreen("Recap", named: "recap sheet", in: app)
        assertExists(app.staticTexts["Turn On Apple Intelligence"], named: "unavailable state title")
        assertDoesNotExist(app.buttons["Continue"], named: "disclosure while unavailable")
        attachSmokeScreenshot(named: "transcript_recap_unavailable")
        app.buttons["Done"].firstMatch.tap()
        assertScreen("Transcript", named: "transcript route after dismissing the recap sheet", in: app)
    }

    /// Available: the first request passes through the one-time disclosure,
    /// the canned recap renders with tappable timestamps, and a tap seeks
    /// and dismisses.
    @MainActor
    func testSeededTranscriptRecapDisclosureThenRecapAndSeek() throws {
        let app = makeSeededApp(seedsCompletedTranscript: true, seedsEpisodeProgress: true)
        app.launchArguments.append(Self.transcriptIntelligenceEnableArgument)
        app.launchEnvironment[Self.transcriptIntelligenceAvailabilityEnvironmentKey] = "available"
        app.launch()

        openSeededTranscriptRouteFromAllPlaylist(in: app)
        openTranscriptOptionsMenu(in: app)
        let recap = app.buttons[Self.recapLastFiveMinutesTitle]
        assertExists(recap, named: "recap entry")
        recap.tap()

        assertScreen("Recap", named: "recap sheet", in: app)
        assertExists(app.staticTexts["Use Apple Intelligence?"], named: "one-time disclosure title")
        attachSmokeScreenshot(named: "transcript_recap_disclosure")
        let continueButton = app.buttons["Continue"].firstMatch
        assertExists(continueButton, named: "disclosure Continue action")
        continueButton.tap()

        let chip = app.buttons["Play from 0:04"].firstMatch
        assertExists(chip, named: "citation chip for the sponsor line", timeout: 10)
        assertExists(
            app.staticTexts["A short sponsor read for Seed Sponsor follows the welcome."],
            named: "canned recap bullet"
        )
        attachSmokeScreenshot(named: "transcript_recap_loaded")
        chip.tap()

        XCTAssertTrue(
            app.navigationBars["Recap"].absentOrWait(timeout: 5),
            "tapping a citation should dismiss the recap sheet"
        )
        assertScreen("Transcript", named: "transcript route after seeking", in: app)

        // Seeking from the recap starts playback without presenting Now
        // Playing; the mini player is the way in to read the landed position.
        let openNowPlaying = app.buttons["Open Now Playing"]
        assertExists(openNowPlaying, named: "mini player after seeking from the recap")
        openNowPlaying.tap()
        assertNowPlayingOverlay(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")
        waitForPlaybackElapsed(progress, in: 4..<20, timeout: 8)
        attachSmokeScreenshot(named: "transcript_recap_seeked")
    }

    // MARK: - Transcript Ask (Private Cloud Compute)

    /// Visible but unavailable: with Apple Intelligence scripted off the Ask
    /// entry renders, and the sheet explains instead of building a session.
    @MainActor
    func testSeededTranscriptAskShowsUnavailableStateWhenAppleIntelligenceOff() throws {
        let app = makeSeededApp(seedsCompletedTranscript: true, seedsEpisodeProgress: true)
        app.launchArguments += [Self.transcriptIntelligenceEnableArgument, Self.transcriptIntelligenceAskEnableArgument]
        app.launchEnvironment[Self.transcriptIntelligenceAvailabilityEnvironmentKey] = "appleIntelligenceNotEnabled"
        app.launch()

        openSeededTranscriptRouteFromAllPlaylist(in: app)
        openTranscriptOptionsMenu(in: app)
        let ask = app.buttons[Self.askTitle]
        assertExists(ask, named: "Ask entry with Apple Intelligence off")
        ask.tap()

        assertScreen("Ask", named: "ask sheet", in: app)
        assertExists(app.staticTexts["Turn On Apple Intelligence"], named: "unavailable state title")
        assertDoesNotExist(app.buttons["Continue"], named: "disclosure while unavailable")
        assertDoesNotExist(app.textFields["Transcript Ask Composer"], named: "composer while unavailable")
        attachSmokeScreenshot(named: "transcript_ask_unavailable")
        app.buttons["Done"].firstMatch.tap()
        assertScreen("Transcript", named: "transcript route after dismissing the ask sheet", in: app)
    }

    /// Available: the first open passes through the one-time disclosure, a
    /// suggested question streams a canned answer whose citation chips
    /// resolve against the seeded transcript, and a chip tap seeks and
    /// dismisses.
    @MainActor
    func testSeededTranscriptAskDisclosureThenAnswerAndSeek() throws {
        let app = makeSeededApp(seedsCompletedTranscript: true, seedsEpisodeProgress: true)
        app.launchArguments += [Self.transcriptIntelligenceEnableArgument, Self.transcriptIntelligenceAskEnableArgument]
        app.launchEnvironment[Self.transcriptIntelligenceAvailabilityEnvironmentKey] = "available"
        app.launch()

        openSeededTranscriptRouteFromAllPlaylist(in: app)
        openTranscriptOptionsMenu(in: app)
        let ask = app.buttons[Self.askTitle]
        assertExists(ask, named: "Ask entry")
        ask.tap()

        assertScreen("Ask", named: "ask sheet", in: app)
        assertExists(app.staticTexts["Use Apple Intelligence?"], named: "one-time disclosure title")
        attachSmokeScreenshot(named: "transcript_ask_disclosure")
        let continueButton = app.buttons["Continue"].firstMatch
        assertExists(continueButton, named: "disclosure Continue action")
        continueButton.tap()

        let suggestion = app.buttons["What is this episode about?"].firstMatch
        assertExists(suggestion, named: "suggested question", timeout: 10)
        attachSmokeScreenshot(named: "transcript_ask_intro")
        suggestion.tap()

        assertExists(app.staticTexts["What is this episode about?"], named: "question row")
        let chip = app.buttons["Play from 0:04"].firstMatch
        assertExists(chip, named: "citation chip for the sponsor line", timeout: 10)
        assertExists(
            app.staticTexts["The episode opens with a welcome and a short read for Seed Sponsor."],
            named: "canned answer text"
        )
        assertExists(app.buttons["Play from 0:00"], named: "citation chip for the welcome line")
        assertDoesNotExist(
            app.descendants(matching: .any).matching(identifier: "Transcript Ask Unverified Note").firstMatch,
            named: "unverified note on a verified answer"
        )
        attachSmokeScreenshot(named: "transcript_ask_answered")
        chip.tap()

        XCTAssertTrue(
            app.navigationBars["Ask"].absentOrWait(timeout: 5),
            "tapping a citation should dismiss the ask sheet"
        )
        assertScreen("Transcript", named: "transcript route after seeking", in: app)
        let openNowPlaying = app.buttons["Open Now Playing"]
        assertExists(openNowPlaying, named: "mini player after seeking from an answer")
        openNowPlaying.tap()
        assertNowPlayingOverlay(in: app)
        let progress = playbackProgress(in: app)
        assertExists(progress, named: "Playback Progress control")
        waitForPlaybackElapsed(progress, in: 4..<20, timeout: 8)
        attachSmokeScreenshot(named: "transcript_ask_seeked")
    }

    /// The two calm renderings that never show chips: an answer whose
    /// citations all failed validation (text plus a note) and an
    /// unanswerable question.
    @MainActor
    func testSeededTranscriptAskRendersUnverifiedAndUnanswerableAnswers() throws {
        let app = makeSeededApp(seedsCompletedTranscript: true, seedsEpisodeProgress: true)
        app.launchArguments += [Self.transcriptIntelligenceEnableArgument, Self.transcriptIntelligenceAskEnableArgument]
        app.launchEnvironment[Self.transcriptIntelligenceAvailabilityEnvironmentKey] = "available"
        app.launchEnvironment["OPENCAST_UI_TEST_TRANSCRIPT_ASK_ANSWER"] = "unverified"
        app.launch()

        openSeededTranscriptRouteFromAllPlaylist(in: app)
        openTranscriptOptionsMenu(in: app)
        app.buttons[Self.askTitle].tap()
        assertScreen("Ask", named: "ask sheet", in: app)
        let continueButton = app.buttons["Continue"].firstMatch
        if continueButton.existsOrWait(timeout: 5) {
            continueButton.tap()
        }
        let suggestion = app.buttons["What is this episode about?"].firstMatch
        assertExists(suggestion, named: "suggested question", timeout: 10)
        suggestion.tap()
        assertExists(
            app.descendants(matching: .any).matching(identifier: "Transcript Ask Unverified Note").firstMatch,
            named: "could-not-verify note",
            timeout: 10
        )
        assertDoesNotExist(
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Play from")).firstMatch,
            named: "citation chips on an unverified answer"
        )
        attachSmokeScreenshot(named: "transcript_ask_unverified")
        app.buttons["Done"].firstMatch.tap()

        app.terminate()
        app.launchEnvironment["OPENCAST_UI_TEST_TRANSCRIPT_ASK_ANSWER"] = "unanswerable"
        app.launch()
        openSeededTranscriptRouteFromAllPlaylist(in: app)
        openTranscriptOptionsMenu(in: app)
        app.buttons[Self.askTitle].tap()
        assertExists(app.navigationBars["Ask"], named: "ask sheet (second launch)")
        if continueButton.existsOrWait(timeout: 5) {
            continueButton.tap()
        }
        assertExists(suggestion, named: "suggested question (second launch)", timeout: 10)
        suggestion.tap()
        assertExists(
            app.descendants(matching: .any).matching(identifier: "Transcript Ask Unanswerable").firstMatch,
            named: "transcript-does-not-cover-that rendering",
            timeout: 10
        )
        assertDoesNotExist(
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Play from")).firstMatch,
            named: "citation chips on an unanswerable answer"
        )
        attachSmokeScreenshot(named: "transcript_ask_unanswerable")
    }

    /// Opt-in real Private Cloud Compute Ask round trip from the simulator
    /// (`TEST_RUNNER_OPENCAST_PCC_E2E=1`): eligibility follows the host Mac,
    /// so this is a local smoke, never a gate.
    @MainActor
    func testSeededTranscriptAskFromPrivateCloudComputeOnSimulator() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["OPENCAST_PCC_E2E"] == "1" || environment["TEST_RUNNER_OPENCAST_PCC_E2E"] == "1" else {
            throw XCTSkip("Set TEST_RUNNER_OPENCAST_PCC_E2E=1 to run the real PCC ask smoke.")
        }
        let app = makeSeededApp(seedsCompletedTranscript: true, seedsEpisodeProgress: true)
        app.launchArguments += [Self.transcriptIntelligenceEnableArgument, Self.transcriptIntelligenceAskEnableArgument]
        app.launch()

        openSeededTranscriptRouteFromAllPlaylist(in: app)
        openTranscriptOptionsMenu(in: app)
        let ask = app.buttons[Self.askTitle]
        assertExists(ask, named: "Ask entry with the host's Apple Intelligence")
        ask.tap()
        assertScreen("Ask", named: "ask sheet", in: app)
        let continueButton = app.buttons["Continue"].firstMatch
        if continueButton.existsOrWait(timeout: 5) {
            continueButton.tap()
        }
        let suggestion = app.buttons["What is this episode about?"].firstMatch
        assertExists(suggestion, named: "suggested question", timeout: 15)
        suggestion.tap()
        let answered = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Play from")).firstMatch
        let unanswerable = app.descendants(matching: .any).matching(identifier: "Transcript Ask Unanswerable").firstMatch
        let unverified = app.descendants(matching: .any).matching(identifier: "Transcript Ask Unverified Note").firstMatch
        let failure = app.descendants(matching: .any).matching(identifier: "Transcript Ask Failure").firstMatch
        let outcome = XCTWaiter.wait(for: [
            XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true"),
                object: app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@ OR label BEGINSWITH %@", ["Transcript Ask Unanswerable", "Transcript Ask Unverified Note", "Transcript Ask Failure"], "Play from")).firstMatch
            )
        ], timeout: 120)
        XCTAssertEqual(outcome, .completed, "a real PCC turn should end in an answer, a decline, or a calm failure")
        attachSmokeScreenshot(named: "transcript_ask_pcc_simulator")
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "transcript_ask_pcc_simulator_hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        let note = XCTAttachment(string: "answered=\(answered.exists) unanswerable=\(unanswerable.exists) unverified=\(unverified.exists) failure=\(failure.exists)")
        note.name = "transcript_ask_pcc_simulator_outcome"
        note.lifetime = .keepAlways
        add(note)
    }


    @MainActor
    func testSeededLibraryListsPlaylistsAndOpensDetail() throws {
        let app = makeSeededApp(seedsPlaylists: true)
        app.launch()

        walkSeededPlaylistsFromLibrary(in: app, screenshotSuffix: "")
    }

    @MainActor
    func testSeededNewPlaylistFromLibraryAddMenu() throws {
        let app = makeSeededApp(seedsPlaylists: true)
        app.launch()

        openLibrary(in: app)
        assertLibraryPlaylistCount(3, in: app)

        let addMenu = toolbarButton("Add", in: "Library", of: app)
        assertHittable(addMenu, named: "Library Add menu")
        addMenu.tap()
        // A toolbar menu item may not carry its identifier, so the label counts too.
        let newPlaylistItem = app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "New Playlist", "New Playlist…")
        ).firstMatch
        assertHittable(newPlaylistItem, named: "Library Add menu New Playlist item")
        for (identifier, label) in [
            ("Search for Podcasts", "Search for Podcasts"),
            ("Add by Feed URL", "Add by Feed URL…"),
            ("Import OPML File", "Import OPML File…")
        ] {
            assertExists(
                app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", identifier, label)).firstMatch,
                named: "Library Add menu \(identifier) item"
            )
        }
        assertDoesNotExist(
            app.buttons.matching(
                NSPredicate(format: "identifier == %@ OR label == %@", "New Smart Playlist", "New Smart Playlist\u{2026}")
            ).firstMatch,
            named: "Library Add menu New Smart Playlist item"
        )
        attachSmokeScreenshot(named: "playlists_library_add_menu")
        newPlaylistItem.tap()

        submitNewPlaylistSheet(name: "UI Test Playlist", color: nil, in: app)
        // Creating from Library opens the new playlist once the sheet has closed.
        assertExists(
            app.navigationBars["UI Test Playlist"],
            named: "new playlist detail after creating from Library",
            timeout: 10
        )
        attachSmokeScreenshot(named: "playlists_library_new_playlist_detail")

        tapBackButton(in: app)
        assertExists(app.navigationBars["Library"], named: "Library after leaving the new playlist")
        assertLibraryPlaylistCount(4, in: app)
        attachSmokeScreenshot(named: "playlists_library_rows_after_create")
    }

    /// The shows and playlists draw while the episode load is still running,
    /// instead of a spinner.
    @MainActor
    func testSeededLibraryDrawsRowsBeforeEpisodesLoad() throws {
        // Long enough to outlast launch and navigation on a slow runner.
        let loadDelay: TimeInterval = 20
        let app = makeSeededApp(seedsPlaylists: true)
        app.launchEnvironment["OPENCAST_UI_TEST_LIBRARY_LOAD_DELAY_MILLISECONDS"] = String(Int(loadDelay * 1000))
        app.launch()

        openLibrary(in: app)
        let showRow = app.descendants(matching: .any)
            .matching(identifier: Self.seededSubscriptionRowIdentifier).firstMatch
        // A first launch after a simulator boot can take longer than the
        // default wait to draw; still well inside the episode load delay.
        assertExists(showRow, named: "Seeded show row", timeout: 15)
        assertLibraryPlaylistCount(3, in: app)
        // Playlist counts need the episodes, so their absence shows the
        // rows drew before the delayed episode load finished.
        let episodeCount = app.staticTexts.matching(NSPredicate(format: "label == %@", "1 episode")).firstMatch
        XCTAssertFalse(episodeCount.exists, "The Library rows should draw before the episodes load")
        attachSmokeScreenshot(named: "library_rows_before_episodes")

        XCTAssertTrue(episodeCount.waitForExistence(timeout: loadDelay + 10), "Playlist counts should appear once the episodes load")
        attachSmokeScreenshot(named: "library_rows_after_episodes")
    }

    @MainActor
    func testSeededPlaylistsLightModeScreenshots() throws {
        let app = makeSeededApp(forcesDarkMode: false, forcesLightMode: true, seedsPlaylists: true)
        app.launch()

        walkSeededPlaylistsFromLibrary(in: app, screenshotSuffix: "_light")
    }

    @MainActor
    func testSeededPlaylistPlayStartsWithoutConfirmation() throws {
        let app = makeSeededApp(seedsPlaylists: true, seedsPlaylistQueueItems: true)
        app.launch()

        openLibraryPlaylists(in: app)
        openSeededCommutePlaylist(in: app)
        tapPlaylistPlay(Self.commutePlaylistID, in: app)

        // Play presents the card at once; there is no queue to confirm
        // replacing.
        assertNowPlayingOverlay(in: app)
        dismissNowPlayingOverlay(in: app)

        assertExists(
            app.descendants(matching: .any)["mini-player-expanded"].firstMatch,
            named: "expanded mini player"
        )
        assertValue(
            of: app.buttons["Open Now Playing"].firstMatch,
            becomes: "Deterministic UI Episode, playing from Seeded Commute, 3 left",
            named: "mini player"
        )
        attachSmokeScreenshot(named: "playlists_mini_player_source_line")

        // Play is on the Library row, so the Library root is showing and the
        // pill is the only way a Seeded Commute detail can appear later.
        assertExists(app.navigationBars["Library"], named: "Library after Play")
        let miniPlayer = app.buttons["Open Now Playing"].firstMatch
        assertHittable(miniPlayer, named: "mini player on Library")
        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)

        let pill = assertNowPlayingSourcePill(reads: "Playing from Seeded Commute", in: app)
        attachSmokeScreenshot(named: "playlists_now_playing_source_pill")

        pill.tap()
        XCTAssertTrue(
            nowPlayingOverlay(in: app).absentOrWait(timeout: 5),
            "Tapping the source pill should dismiss Now Playing"
        )
        assertExists(app.navigationBars["Seeded Commute"], named: "Seeded Commute detail from the source pill")
        let libraryTab = app.tabBars.buttons["Library"]
        assertExists(libraryTab, named: "Library tab")
        XCTAssertTrue(libraryTab.isSelected, "The source pill should push onto the current tab")
        attachSmokeScreenshot(named: "playlists_source_pill_opens_detail")
    }

    @MainActor
    func testTappingRestoredEpisodeInPlaylistAdoptsPlaylist() throws {
        // The restored episode was started outside any playlist.
        let app = makeSeededApp(seedsEpisodeProgress: true, seedsPlaylists: true)
        app.launch()

        let miniPlayer = app.buttons["Open Now Playing"].firstMatch
        assertExists(miniPlayer, named: "restored mini player", timeout: 10)

        openLibraryPlaylists(in: app)
        openSeededCommutePlaylist(in: app)
        let row = app.descendants(matching: .any)["playlist-episode-ui-test-episode-1"].firstMatch
        assertHittable(row, named: "restored episode's Seeded Commute row")
        row.tap()

        assertNowPlayingOverlay(in: app)
        assertNowPlayingSourcePill(reads: "Playing from Seeded Commute", in: app)
    }

    @MainActor
    func testEpisodePagePlayThenPlaylistRowAdoptsPlaylist() throws {
        // The row's long-press menu can make XCUITest wait for idle.
        executionTimeAllowance = 600
        let app = makeSeededApp(seedsPlaylists: true)
        app.launch()

        // Start from the episode page: playback outside any playlist.
        openEpisodeDetailFromContextMenu(
            seededShowEpisodeRow(in: app),
            in: app,
            named: "seeded show episode",
            expectsGoToShow: false
        )
        let control = episodePlaybackControl(in: app)
        assertHittable(control, named: "episode page play control")
        control.tap()
        if nowPlayingOverlay(in: app).waitForExistence(timeout: 5) {
            dismissNowPlayingOverlay(in: app)
        }
        let miniPlayer = app.buttons["Open Now Playing"].firstMatch
        assertExists(miniPlayer, named: "mini player after episode page play")
        XCTAssertFalse(
            (miniPlayer.value as? String)?.contains("playing from") == true,
            "episode page play should not be tied to a playlist"
        )

        // Pause it from the episode page.
        assertHittable(control, named: "episode page pause control")
        control.tap()

        // Play it again from a playlist that lists it.
        openLibraryPlaylists(in: app)
        openSeededCommutePlaylist(in: app)
        let row = app.descendants(matching: .any)["playlist-episode-ui-test-episode-1"].firstMatch
        assertHittable(row, named: "paused episode's Seeded Commute row")
        row.tap()

        assertNowPlayingOverlay(in: app)
        assertNowPlayingSourcePill(reads: "Playing from Seeded Commute", in: app)
    }

    @MainActor
    func testSeededPlaylistSourceShowsInMiniPlayerAndNowPlaying() throws {
        let app = makeSeededApp(
            seedsEpisodeProgress: true,
            seedsUpNextQueue: true,
            seedsPlaylists: true,
            seedsPlaylistQueueItems: true,
            seedsPlaylistPlaybackSource: true
        )
        app.launch()

        let miniPlayer = app.buttons["Open Now Playing"].firstMatch
        assertExists(miniPlayer, named: "restored mini player", timeout: 10)
        assertValue(
            of: miniPlayer,
            becomes: "Deterministic UI Episode, playing from Seeded Commute, 3 left",
            named: "restored mini player",
            timeout: 10
        )
        attachSmokeScreenshot(named: "playlists_source_restored_mini_player")

        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)
        assertNowPlayingSourcePill(reads: "Playing from Seeded Commute", in: app)
        attachSmokeScreenshot(named: "playlists_source_now_playing")

        let moreActions = app.buttons["More Actions"].firstMatch
        assertHittable(moreActions, named: "Now Playing More Actions menu")
        moreActions.tap()
        let showPlaylist = app.buttons["Go to Seeded Commute"].firstMatch
        assertHittable(showPlaylist, named: "Go to Seeded Commute More item")
        attachSmokeScreenshot(named: "playlists_source_more_menu")
        showPlaylist.tap()

        XCTAssertTrue(
            nowPlayingOverlay(in: app).absentOrWait(timeout: 5),
            "Go to Seeded Commute should dismiss Now Playing"
        )
        assertExists(app.navigationBars["Seeded Commute"], named: "Seeded Commute detail from the More menu")
        assertValue(
            of: app.buttons["Open Now Playing"].firstMatch,
            becomes: "Deterministic UI Episode, playing from Seeded Commute, 3 left",
            named: "mini player after Go to Seeded Commute"
        )
    }

    @MainActor
    func testSeededPlaylistDownloadAllStartsForegroundDownloads() throws {
        let app = makeSeededApp(seedsPlaylists: true, seedsPlaylistQueueItems: true)
        app.launch()

        openLibraryPlaylists(in: app)
        openSeededCommutePlaylist(in: app)
        // A stray tap to close the menu would cancel the confirmation.
        choosePlaylistAction("Download All", closesMenuIfStillOpen: false, in: app)
        assertExists(
            elementContaining(label: "Download 4 Episodes?", in: app),
            named: "Download All confirmation"
        )
        let confirm = app.buttons["Download 4 Episodes"].firstMatch
        assertHittable(confirm, named: "Download 4 Episodes button")
        attachSmokeScreenshot(named: "playlists_download_all_dialog")
        confirm.tap()
        assertDoesNotExist(confirm, named: "Download All confirmation after confirming", timeout: 5)
        XCTAssertFalse(app.alerts["Playlist Error"].exists, "Download All should not report a playlist error")

        assertSectionItemExists("Downloads", named: "Downloads tab", in: app)
        let downloadsTab = sectionItem("Downloads", in: app)
        assertHittable(downloadsTab, named: "Downloads tab")
        downloadsTab.tap()
        assertScreen("Downloads", named: "Downloads navigation bar", in: app)

        // The seeded audio is a local file, so each download is a quick copy.
        // The Ad Detection section pushes the last downloaded row below the
        // fold, and an off-screen row is not in the hierarchy.
        let completedRow = app.buttons.matching(identifier: Self.seededEpisodeRowIdentifier).firstMatch
        scrollUntilExists(completedRow, in: app)
        attachSmokeScreenshot(named: "playlists_download_all_downloads_tab")

        // The storage summary lives on the Storage screen off the Downloads options menu.
        let options = app.navigationBars["Downloads"].buttons["Download Options"]
        assertHittable(options, named: "Download Options menu")
        options.tap()
        let storageButton = app.buttons["Storage"].firstMatch
        assertHittable(storageButton, named: "Downloads Storage menu item")
        storageButton.tap()
        assertScreen("Storage", named: "Downloads Storage screen", in: app)
        assertExists(
            elementContaining(label: "4 episodes,", in: app),
            named: "four completed downloads in the storage summary",
            timeout: 30
        )
    }

    /// At accessibility sizes the controls fill the card, so the source pill
    /// steps aside and the More menu is the route back to the playlist.
    @MainActor
    func testSeededPlaylistSourcePillStepsAsideAtAccessibilityXXXL() throws {
        let app = makeSeededApp(
            seedsEpisodeProgress: true,
            seedsUpNextQueue: true,
            seedsPlaylists: true,
            seedsPlaylistQueueItems: true,
            seedsPlaylistPlaybackSource: true,
            preferredContentSizeCategoryName: "UICTContentSizeCategoryAccessibilityXXXL"
        )
        app.launch()

        let miniPlayer = app.buttons["Open Now Playing"].firstMatch
        assertExists(miniPlayer, named: "restored mini player", timeout: 10)
        miniPlayer.tap()
        assertNowPlayingOverlay(in: app)
        assertExists(
            nowPlayingOverlay(in: app).buttons["Audio"].firstMatch,
            named: "Now Playing Audio control at Accessibility XXXL"
        )
        assertDoesNotExist(
            nowPlayingSourcePill(in: app),
            named: "source pill at Accessibility XXXL",
            timeout: 2
        )

        let moreActions = app.buttons["More Actions"].firstMatch
        assertHittable(moreActions, named: "Now Playing More Actions menu")
        moreActions.tap()
        let showPlaylist = app.buttons["Go to Seeded Commute"].firstMatch
        // At this size the menu runs about three pages and opens scrolled to
        // the end nearest the button, so the item sits above and isn't loaded.
        // Drag in window points taken once: the item used to find the list
        // can scroll out of it.
        let goToEpisode = app.buttons["Go to Episode"].firstMatch
        assertExists(goToEpisode, named: "Go to Episode More item at Accessibility XXXL")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let from = origin.withOffset(CGVector(dx: goToEpisode.frame.midX, dy: goToEpisode.frame.midY))
        let to = from.withOffset(CGVector(dx: 0, dy: 300))
        for _ in 0..<4 where !showPlaylist.waitForExistence(timeout: 1) {
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        assertExists(showPlaylist, named: "Go to Seeded Commute More item at Accessibility XXXL")
        attachSmokeScreenshot(named: "playlists_source_more_menu_accessibility_xxxl")
        showPlaylist.tap()

        XCTAssertTrue(
            nowPlayingOverlay(in: app).absentOrWait(timeout: 5),
            "Go to Seeded Commute should dismiss Now Playing"
        )
        assertScreen("Seeded Commute", named: "Seeded Commute detail from the More menu", in: app)
    }

    /// Seeded Unplayed runs the default rule over the library. With the queue
    /// items seeded every episode is 600 s, so Unplayed matches Deterministic
    /// UI Episode and Queued UI Episode 1–3, oldest first, and Played matches
    /// only Playlist UI Episode 2. Newest First then puts Deterministic UI
    /// Episode first, for Play.
    @MainActor
    func testSeededSmartPlaylistSettingsEditRulesInPlaceAndPlay() throws {
        let app = makeSeededApp(seedsPlaylists: true, seedsPlaylistQueueItems: true)
        app.launch()

        // Newest first; the default rule lists them oldest first.
        let unplayedEpisodeIDs = ["ui-test-episode-1"] + Self.seededQueuedEpisodeIDs
        openLibraryPlaylists(in: app)
        assertExists(playlistCollectionItem(Self.smartPlaylistID, in: app), named: "Seeded Unplayed row")
        attachSmokeScreenshot(named: "playlists_smart_collection")

        openSeededSmartPlaylist(in: app)
        openPlaylistSettings(in: app)
        assertSmartRuleSettings(Self.defaultSmartRuleSettings, in: app)
        closePlaylistSettings(in: app)
        assertExists(smartPlaylistRow(Self.seededQueuedEpisodeIDs[2], in: app), named: "Queued UI Episode 3 row")
        attachSmokeScreenshot(named: "playlists_smart_detail_default")
        assertSmartPlaylistRows(unplayedEpisodeIDs.reversed(), in: app)
        openPlaylistSettings(in: app)

        chooseSmartRuleOption(
            "Played",
            forClause: "Status",
            screenshotName: "playlists_smart_status_menu",
            in: app
        )
        closePlaylistSettings(in: app)
        assertExists(smartPlaylistRow(Self.playedPlaylistEpisodeID, in: app), named: "Playlist UI Episode 2 row")
        for episodeID in unplayedEpisodeIDs {
            assertDoesNotExist(smartPlaylistRow(episodeID, in: app), named: "\(episodeID) row under Played", timeout: 5)
        }
        attachSmokeScreenshot(named: "playlists_smart_detail_played")

        // The store reseeds on relaunch, so reopening is how the saved rule shows.
        tapBackButton(in: app)
        assertExists(app.navigationBars["Library"], named: "Library after the rule change")
        openSeededSmartPlaylist(in: app)
        openPlaylistSettings(in: app)
        assertSmartRuleSettings([(clause: "Status", value: "Played")], in: app)

        chooseSmartRuleOption("Unplayed", forClause: "Status", in: app)
        closePlaylistSettings(in: app)
        assertExists(smartPlaylistRow(Self.seededQueuedEpisodeIDs[2], in: app), named: "Queued UI Episode 3 row under Unplayed")
        assertDoesNotExist(
            smartPlaylistRow(Self.playedPlaylistEpisodeID, in: app),
            named: "Playlist UI Episode 2 row under Unplayed",
            timeout: 5
        )
        openPlaylistSettings(in: app)
        chooseSmartRuleOption("Newest First", forClause: "Sort", screenshotName: "playlists_sort_menu", in: app)
        closePlaylistSettings(in: app)
        assertSmartPlaylistRows(unplayedEpisodeIDs, in: app)

        tapPlaylistPlay(Self.smartPlaylistID, in: app)
        assertNowPlayingOverlay(in: app)
        assertNowPlayingTitle(reads: "Deterministic UI Episode", in: app)
        assertNowPlayingSourcePill(reads: "Playing from Seeded Unplayed", in: app)
        dismissNowPlayingOverlay(in: app)
        assertValue(
            of: app.buttons["Open Now Playing"].firstMatch,
            becomes: "Deterministic UI Episode, playing from Seeded Unplayed, 3 left",
            named: "mini player"
        )
        attachSmokeScreenshot(named: "playlists_smart_mini_player_source_line")
    }

    @MainActor
    func testSeededNewPlaylistOpensDetailWithDefaultRules() throws {
        let app = makeSeededApp(seedsPlaylists: true)
        app.launch()

        openLibraryPlaylists(in: app)
        let addMenu = app.navigationBars["Library"].buttons["Add"]
        assertHittable(addMenu, named: "Library Add menu")
        addMenu.tap()
        // A toolbar menu item may not carry its identifier, so the label counts too.
        let newPlaylist = app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "New Playlist", "New Playlist\u{2026}")
        ).firstMatch
        assertHittable(newPlaylist, named: "Library Add menu New Playlist item")
        newPlaylist.tap()
        submitNewPlaylistSheet(name: "UI Test Smart", color: "Teal", in: app)

        // A new playlist opens at once, so its rules can be set.
        assertExists(app.navigationBars["UI Test Smart"], named: "UI Test Smart detail", timeout: 10)
        openPlaylistSettings(in: app)
        assertSmartRuleSettings(Self.defaultSmartRuleSettings, in: app)
        // The color picked at creation is the one Settings shows chosen.
        let tealSwatch = app.buttons["Playlist Color Teal"]
        assertExists(tealSwatch, named: "Playlist Settings Teal color")
        XCTAssertTrue(tealSwatch.isSelected, "The color picked at creation should be selected in Playlist Settings")
        app.buttons["Playlist Color Purple"].tap()
        XCTAssertTrue(
            waitUntil { app.buttons["Playlist Color Purple"].isSelected },
            "Picking a color in Playlist Settings should select it"
        )
        closePlaylistSettings(in: app)
        // Without the queue items the library holds one unplayed episode.
        assertExists(smartPlaylistRow("ui-test-episode-1", in: app), named: "Deterministic UI Episode row")
        assertDoesNotExist(
            smartPlaylistRow(Self.playedPlaylistEpisodeID, in: app),
            named: "played Playlist UI Episode 2 row"
        )
        attachSmokeScreenshot(named: "playlists_smart_created")

        tapBackButton(in: app)
        assertExists(app.navigationBars["Library"], named: "Library after leaving the new detail")
        assertExists(playlistCollectionItem(named: "UI Test Smart", in: app), named: "UI Test Smart row")
        attachSmokeScreenshot(named: "playlists_smart_created_collection")
    }

    /// A playlist listing several episodes offers Edit, which shows reorder
    /// handles without changing the order or the Sort setting; Done leaves
    /// edit mode. Dragging itself is covered by unit tests.
    @MainActor
    func testSeededSmartPlaylistEditButtonTogglesReorderMode() throws {
        let app = makeSeededApp(seedsPlaylists: true, seedsPlaylistQueueItems: true)
        app.launch()

        // Oldest first, as the default rule lists them.
        let listedEpisodeIDs = Array((["ui-test-episode-1"] + Self.seededQueuedEpisodeIDs).reversed())
        openLibraryPlaylists(in: app)
        openSeededSmartPlaylist(in: app)
        assertSmartPlaylistRows(listedEpisodeIDs, in: app)

        let navigationBar = app.navigationBars["Seeded Unplayed"]
        let edit = navigationBar.buttons["Edit"]
        assertHittable(edit, named: "Seeded Unplayed Edit button")
        edit.tap()

        let done = navigationBar.buttons["Done"]
        assertHittable(done, named: "Seeded Unplayed Done button")
        let reorderHandles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reorder"))
        XCTAssertTrue(
            waitUntil { reorderHandles.count == listedEpisodeIDs.count },
            "Edit should show a reorder handle on each row, found \(reorderHandles.count)"
        )
        assertSmartPlaylistRows(listedEpisodeIDs, in: app)
        attachSmokeScreenshot(named: "playlists_smart_detail_editing")

        done.tap()
        assertHittable(edit, named: "Seeded Unplayed Edit button after Done")
        XCTAssertTrue(
            waitUntil { reorderHandles.count == 0 },
            "Done should hide the reorder handles, found \(reorderHandles.count)"
        )

        // Entering and leaving edit mode saves no order, so Sort stays put.
        openPlaylistSettings(in: app)
        assertSmartRuleSettings([(clause: "Sort", value: "Oldest First")], in: app)
        closePlaylistSettings(in: app)
    }

    /// A playlist listing one episode has nothing to reorder, so it offers no
    /// Edit button.
    @MainActor
    func testSeededSmartPlaylistWithOneEpisodeHasNoEditButton() throws {
        let app = makeSeededApp(seedsPlaylists: true)
        app.launch()

        openLibraryPlaylists(in: app)
        openSeededSmartPlaylist(in: app)
        // Without the queue items the library holds one unplayed episode.
        assertExists(smartPlaylistRow("ui-test-episode-1", in: app), named: "Deterministic UI Episode row")
        assertDoesNotExist(
            app.navigationBars["Seeded Unplayed"].buttons["Edit"],
            named: "Seeded Unplayed Edit button",
            timeout: 3
        )
        attachSmokeScreenshot(named: "playlists_smart_detail_single_no_edit")
    }

    /// The Shows chip opens a sheet over a 30-show library. A show picked far
    /// down the list stays where it was, checked, so the next pick is one tap
    /// away: an iOS 27 menu rebuilt itself on every pick and jumped back to
    /// the top. Picked shows play in pick order until Reorder drags them into
    /// another. Picks save as they are made and survive leaving the playlist,
    /// and unchecking the last listed show returns the rule to All Shows.
    @MainActor
    func testSeededSmartPlaylistShowsPickerKeepsItsPlaceAcrossPicks() throws {
        // On iOS 27.2 the playlist and picker sheets' menus keep the app from idling, so XCUITest waits
        // up to 60 s before taps; a slow runner overruns the default 180 s.
        executionTimeAllowance = 600
        let app = makeSeededApp(seedsPlaylists: true, extraFeedCount: 30)
        app.launch()

        openLibraryPlaylists(in: app)
        openSeededSmartPlaylist(in: app)
        openPlaylistSettings(in: app)
        assertSmartRuleSettings([(clause: "Shows", value: "All Shows")], in: app)
        openShowsPicker(in: app)
        let allShows = showsPickerRow("All Shows", in: app)
        assertExists(allShows, named: "All Shows picker row")
        XCTAssertTrue(allShows.isSelected, "All Shows should be checked while the rule names no shows")
        assertExists(app.searchFields.firstMatch, named: "Shows picker search field")
        attachSmokeScreenshot(named: "playlists_smart_shows_picker_open")

        let farShow = showsPickerRow("UI Test Extra Show 25", in: app)
        scrollShowsPicker(toReveal: farShow, in: app)
        XCTAssertTrue(waitForStableFrame(of: farShow), "The picker should stop scrolling before the pick")
        let frameBeforePick = farShow.frame
        attachSmokeScreenshot(named: "playlists_smart_shows_picker_scrolled")
        farShow.tap()
        XCTAssertTrue(waitUntil { farShow.isSelected }, "UI Test Extra Show 25 should be checked after the pick")
        // Long enough for the save to re-render the settings under the picker.
        usleep(1_500_000)
        attachSmokeScreenshot(named: "playlists_smart_shows_picker_after_pick")
        XCTAssertTrue(
            farShow.exists && farShow.isHittable,
            "UI Test Extra Show 25 should stay on screen after picking it; it moved from \(frameBeforePick) to \(farShow.frame)"
        )
        XCTAssertEqual(
            farShow.frame.midY,
            frameBeforePick.midY,
            accuracy: 2,
            "Picking a show should not scroll the picker"
        )

        let neighbour = showsPickerRow("UI Test Extra Show 26", in: app)
        scrollShowsPicker(toReveal: neighbour, in: app)
        XCTAssertTrue(waitForStableFrame(of: neighbour), "The picker should stop scrolling before the second pick")
        let neighbourFrameBeforePick = neighbour.frame
        neighbour.tap()
        XCTAssertTrue(waitUntil { neighbour.isSelected }, "UI Test Extra Show 26 should be checked after the pick")
        usleep(1_000_000)
        XCTAssertEqual(
            neighbour.frame.midY,
            neighbourFrameBeforePick.midY,
            accuracy: 2,
            "A second pick should not scroll the picker either"
        )
        XCTAssertTrue(farShow.isSelected, "UI Test Extra Show 25 should stay checked after a second pick")

        closeShowsPicker(in: app)
        assertSmartRuleSettings([(clause: "Shows", value: "2 Shows")], in: app)
        closePlaylistSettings(in: app)
        // Each extra show has one unplayed episode.
        assertSmartPlaylistRows(["ui-test-extra-episode-25", "ui-test-extra-episode-26"], in: app)
        attachSmokeScreenshot(named: "playlists_smart_shows_picked")

        openPlaylistSettings(in: app)
        openShowsPicker(in: app)
        reorderPickedShows(
            moving: "https://example.com/ui-test-extra-26.xml",
            above: "https://example.com/ui-test-extra-25.xml",
            in: app
        )
        closeShowsPicker(in: app)
        closePlaylistSettings(in: app)
        assertSmartPlaylistRows(["ui-test-extra-episode-26", "ui-test-extra-episode-25"], in: app)
        attachSmokeScreenshot(named: "playlists_smart_shows_reordered")

        // The store reseeds on relaunch, so reopening is how the saved rule shows.
        tapBackButton(in: app)
        assertExists(app.navigationBars["Library"], named: "Library after picking shows")
        openSeededSmartPlaylist(in: app)
        openPlaylistSettings(in: app)
        assertSmartRuleSettings([(clause: "Shows", value: "2 Shows")], in: app)
        openShowsPicker(in: app)
        XCTAssertFalse(allShows.isSelected, "All Shows should be unchecked while the rule names shows")
        scrollShowsPicker(toReveal: farShow, in: app)
        scrollShowsPicker(toReveal: neighbour, in: app)
        XCTAssertTrue(farShow.isSelected, "The saved rule should still list UI Test Extra Show 25")
        XCTAssertTrue(neighbour.isSelected, "The saved rule should still list UI Test Extra Show 26")

        farShow.tap()
        XCTAssertTrue(waitUntil { !farShow.isSelected }, "UI Test Extra Show 25 should uncheck")
        neighbour.tap()
        XCTAssertTrue(waitUntil { !neighbour.isSelected }, "UI Test Extra Show 26 should uncheck")
        closeShowsPicker(in: app)
        assertSmartRuleSettings([(clause: "Shows", value: "All Shows")], in: app)
    }

    private static let transcriptIntelligenceAskEnableArgument = "--transcript-intelligence-ask-enabled"
    private static let askTitle = "Ask About This Episode"

    private static let transcriptIntelligenceEnableArgument = "--transcript-intelligence-enabled"
    private static let transcriptIntelligenceAvailabilityEnvironmentKey = "OPENCAST_UI_TEST_TRANSCRIPT_INTELLIGENCE_AVAILABILITY"
    private static let recapLastFiveMinutesTitle = "Recap the Last 5 Minutes"
    private static let recapSoFarTitle = "Recap So Far"

    /// Detail route, never playback: the recap playhead then comes from the
    /// seeded progress record (90 s), which clears the five-minute entry's
    /// threshold without the fixture audio having to play.
    @MainActor
    private func openSeededTranscriptRouteFromAllPlaylist(in app: XCUIApplication) {
        openAllPlaylist(in: app)
        let inboxEpisode = seededEpisodeRow(in: app)
        assertExists(inboxEpisode, named: "seeded inbox episode")
        inboxEpisode.press(forDuration: 1.2)
        let detailsAction = app.buttons["Go to Episode"]
        assertExists(detailsAction, named: "seeded inbox episode details context action")
        detailsAction.tap()
        assertExists(app.buttons["Play Episode"], named: "seeded episode detail")

        let readTranscriptButton = app.buttons["Read Transcript"]
        scrollUntilHittable(readTranscriptButton, in: app)
        assertExists(readTranscriptButton, named: "Read Transcript button")
        readTranscriptButton.tap()
        assertScreen("Transcript", named: "Transcript route", in: app)
    }

    @MainActor
    private func makeSeededApp(
        forcesDarkMode: Bool = true,
        forcesLightMode: Bool = false,
        seedsCompletedDownload: Bool = false,
        seedsChapters: Bool = false,
        seedsFailedDownload: Bool = false,
        seedsTranscriptionModel: Bool = false,
        seedsCompletedTranscript: Bool = false,
        completesTranscriptRequests: Bool = false,
        seedsCompletedAdAnalysis: Bool = false,
        seedsAdAnalysisSpanAtStart: Bool = false,
        seedsStaleAdAnalysis: Bool = false,
        seedsOutdatedPolicyAdAnalysis: Bool = false,
        seedsLowConfidenceAdAnalysis: Bool = false,
        seedsBadAudioURL: Bool = false,
        seedsEpisodeProgress: Bool = false,
        seedsArtworkPreview: Bool = false,
        seedsVariedArtworkPreviews: Bool = false,
        seedsPerEpisodeVoiceBoost: Bool = false,
        seedsLongShowNotes: Bool = false,
        seedsUpNextQueue: Bool = false,
        seedsPlaylists: Bool = false,
        seedsPlaylistQueueItems: Bool = false,
        seedsPlaylistPlaybackSource: Bool = false,
        seedsLibraryNewEpisodes: Bool = false,
        seededLibraryLayout: String? = nil,
        audioDurationSeconds: Int? = nil,
        skipIntroSeconds: Double? = nil,
        podcastPlaybackRate: Double? = nil,
        extraFeedCount: Int = 0,
        artworkVariant: String? = nil,
        preferredContentSizeCategoryName: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "--opencast-ui-testing",
            "--opencast-seed-ui-library"
        ]
        app.launchEnvironment["OPENCAST_UI_TESTING"] = "1"
        app.launchEnvironment["OPENCAST_SEED_UI_LIBRARY"] = "1"
        if optionalEnvironmentValue("OPENCAST_FRAME_PROBE") == "1" {
            app.launchArguments.append("--opencast-frame-probe")
            app.launchEnvironment["OPENCAST_FRAME_PROBE"] = "1"
        }
        if forcesDarkMode {
            app.launchArguments.append("--opencast-force-dark-mode")
            app.launchEnvironment["OPENCAST_FORCE_DARK_MODE"] = "1"
        }
        if forcesLightMode {
            app.launchArguments.append("--opencast-force-light-mode")
            app.launchEnvironment["OPENCAST_FORCE_LIGHT_MODE"] = "1"
        }
        if seedsCompletedDownload {
            app.launchArguments.append("--opencast-seed-completed-download")
            app.launchEnvironment["OPENCAST_SEED_COMPLETED_DOWNLOAD"] = "1"
        }
        if seedsChapters {
            app.launchEnvironment["OPENCAST_SEED_CHAPTERS"] = "1"
        }
        if seedsFailedDownload {
            app.launchArguments.append("--opencast-seed-failed-download")
            app.launchEnvironment["OPENCAST_SEED_FAILED_DOWNLOAD"] = "1"
        }
        if seedsTranscriptionModel {
            app.launchArguments.append("--opencast-seed-transcription-model")
            app.launchEnvironment["OPENCAST_SEED_TRANSCRIPTION_MODEL"] = "1"
        }
        if seedsCompletedTranscript {
            app.launchArguments.append("--opencast-seed-completed-transcript")
            app.launchEnvironment["OPENCAST_SEED_COMPLETED_TRANSCRIPT"] = "1"
        }
        if completesTranscriptRequests {
            app.launchArguments.append("--opencast-complete-transcript-requests")
            app.launchEnvironment["OPENCAST_UI_TEST_COMPLETE_TRANSCRIPT_REQUESTS"] = "1"
            app.launchArguments.append("--opencast-apple-speech-fake-assets=installed")
            app.launchEnvironment["OPENCAST_APPLE_SPEECH_FAKE_ASSETS"] = "installed"
        }
        if seedsCompletedAdAnalysis {
            app.launchArguments.append("--opencast-seed-completed-ad-analysis")
            app.launchEnvironment["OPENCAST_SEED_COMPLETED_AD_ANALYSIS"] = "1"
        }
        if seedsAdAnalysisSpanAtStart {
            app.launchArguments.append("--opencast-seed-ad-analysis-span-at-start")
            app.launchEnvironment[Self.seedAdAnalysisSpanAtStartEnvironmentKey] = "1"
        }
        if seedsStaleAdAnalysis {
            app.launchEnvironment["OPENCAST_SEED_STALE_AD_ANALYSIS"] = "1"
        }
        if seedsOutdatedPolicyAdAnalysis {
            app.launchEnvironment["OPENCAST_SEED_OUTDATED_POLICY_AD_ANALYSIS"] = "1"
        }
        if seedsLowConfidenceAdAnalysis {
            app.launchEnvironment["OPENCAST_SEED_LOW_CONFIDENCE_AD_ANALYSIS"] = "1"
        }
        if seedsEpisodeProgress {
            app.launchArguments.append("--opencast-seed-episode-progress")
            app.launchEnvironment["OPENCAST_SEED_EPISODE_PROGRESS"] = "1"
        }
        if seedsArtworkPreview {
            app.launchEnvironment["OPENCAST_SEED_ARTWORK_PREVIEW"] = "1"
        }
        if seedsVariedArtworkPreviews {
            app.launchEnvironment["OPENCAST_SEED_VARIED_ARTWORK_PREVIEWS"] = "1"
        }
        if seedsBadAudioURL {
            app.launchEnvironment["OPENCAST_SEED_BAD_AUDIO_URL"] = "1"
        }
        if seedsPerEpisodeVoiceBoost {
            app.launchEnvironment[Self.seedVoiceBoostModeEnvironmentKey] = Self.perEpisodeVoiceBoostModeValue
        }
        if seedsLongShowNotes {
            app.launchEnvironment["OPENCAST_SEED_LONG_SHOW_NOTES"] = "1"
        }
        if seedsUpNextQueue {
            app.launchEnvironment["OPENCAST_SEED_UP_NEXT_QUEUE"] = "1"
        }
        if seedsPlaylists {
            app.launchEnvironment["OPENCAST_SEED_PLAYLISTS"] = "1"
        }
        if seedsPlaylistQueueItems {
            app.launchEnvironment["OPENCAST_SEED_PLAYLIST_QUEUE_ITEMS"] = "1"
        }
        if seedsPlaylistPlaybackSource {
            app.launchEnvironment["OPENCAST_SEED_PLAYLIST_PLAYBACK_SOURCE"] = "1"
        }
        if seedsLibraryNewEpisodes {
            app.launchEnvironment["OPENCAST_SEED_LIBRARY_NEW_EPISODES"] = "1"
        }
        if let seededLibraryLayout {
            app.launchEnvironment["OPENCAST_SEED_LIBRARY_LAYOUT"] = seededLibraryLayout
        }
        if let audioDurationSeconds = audioDurationSeconds ?? ((seedsUpNextQueue || seedsPlaylistQueueItems) ? 600 : nil) {
            app.launchEnvironment["OPENCAST_SEED_AUDIO_DURATION_SECONDS"] = String(audioDurationSeconds)
        }
        if let skipIntroSeconds {
            app.launchEnvironment["OPENCAST_SEED_SKIP_INTRO_SECONDS"] = String(skipIntroSeconds)
        }
        if let podcastPlaybackRate {
            app.launchEnvironment["OPENCAST_SEED_PODCAST_PLAYBACK_RATE"] = String(podcastPlaybackRate)
        }
        if extraFeedCount > 0 {
            app.launchEnvironment["OPENCAST_SEED_EXTRA_FEED_COUNT"] = String(extraFeedCount)
        }
        if let artworkVariant {
            app.launchEnvironment["OPENCAST_UI_TEST_ARTWORK_VARIANT"] = artworkVariant
        }
        if let preferredContentSizeCategoryName {
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName",
                preferredContentSizeCategoryName
            ]
        }
        return app
    }

    @MainActor
    private func clearSearchFieldForRevampSmoke(
        _ searchField: XCUIElement
    ) {
        searchField.tap()
        let clearButton = searchField.buttons["Clear text"].firstMatch
        if clearButton.existsOrWait(timeout: 2), clearButton.isHittable {
            clearButton.tap()
            return
        }
        guard let value = searchField.value as? String, !value.isEmpty else {
            return
        }
        searchField.typeText(
            String(
                repeating: XCUIKeyboardKey.delete.rawValue,
                count: value.count + 2
            )
        )
    }

    @MainActor
    private func makeCompletedOnboardingApp(
        libraryLoadDelayMilliseconds: Int? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments.append("--opencast-ui-testing")
        app.launchEnvironment["OPENCAST_UI_TESTING"] = "1"
        if let libraryLoadDelayMilliseconds {
            app.launchEnvironment["OPENCAST_UI_TEST_LIBRARY_LOAD_DELAY_MILLISECONDS"] = String(libraryLoadDelayMilliseconds)
        }
        return app
    }

    @MainActor
    private func makeOnboardingApp(
        forcesDarkMode: Bool,
        seedsLibrary: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "--opencast-ui-testing",
            "--opencast-force-onboarding"
        ]
        app.launchEnvironment["OPENCAST_UI_TESTING"] = "1"
        app.launchEnvironment["OPENCAST_FORCE_ONBOARDING"] = "1"
        if seedsLibrary {
            app.launchArguments.append("--opencast-seed-ui-library")
            app.launchEnvironment["OPENCAST_SEED_UI_LIBRARY"] = "1"
        }
        if forcesDarkMode {
            app.launchArguments.append("--opencast-force-dark-mode")
            app.launchEnvironment["OPENCAST_FORCE_DARK_MODE"] = "1"
        } else {
            app.launchArguments.append("--opencast-force-light-mode")
            app.launchEnvironment["OPENCAST_FORCE_LIGHT_MODE"] = "1"
        }
        return app
    }

    @MainActor
    private func artworkPreviewPixelSummary(from screenshot: XCUIScreenshot) throws -> ArtworkPreviewPixelSummary {
        guard let image = UIImage(data: screenshot.pngRepresentation),
              let cgImage = image.cgImage
        else {
            throw XCTSkip("Could not decode row screenshot for artwork preview smoke check.")
        }

        let width = cgImage.width
        let height = cgImage.height
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        )

        let didDraw = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: bitmapInfo.rawValue
            ) else {
                return false
            }

            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didDraw else {
            throw XCTSkip("Could not draw row screenshot for artwork preview smoke check.")
        }

        var previewPixels = 0
        var placeholderPixels = 0
        let scanWidth = max(width / 3, 1)
        for y in 0..<height {
            for x in 0..<scanWidth {
                let offset = (y * width + x) * bytesPerPixel
                let red = pixels[offset]
                let green = pixels[offset + 1]
                let blue = pixels[offset + 2]

                if red > 200, green < 220, blue < 120 {
                    previewPixels += 1
                }
                if red < 110, green > 100, blue > 110 {
                    placeholderPixels += 1
                } else if red > 40, red < 140, green < 140, blue > 120 {
                    placeholderPixels += 1
                }
            }
        }

        return ArtworkPreviewPixelSummary(
            previewPixels: previewPixels,
            placeholderPixels: placeholderPixels
        )
    }

    @MainActor
    private func dominantArtworkPreviewPixelSummary(
        for element: XCUIElement,
        timeout: TimeInterval = 8
    ) throws -> ArtworkPreviewPixelSummary {
        let deadline = Date.now.addingTimeInterval(timeout)
        var latestSummary: ArtworkPreviewPixelSummary?

        while Date.now < deadline {
            let summary = try artworkPreviewPixelSummary(from: element.screenshot())
            latestSummary = summary
            if summary.previewPixels > summary.placeholderPixels * 8 {
                return summary
            }

            RunLoop.current.run(until: Date.now.addingTimeInterval(0.25))
        }

        if let latestSummary {
            return latestSummary
        }

        return try artworkPreviewPixelSummary(from: element.screenshot())
    }

    @MainActor
    private func assertCompactCardPlateIsInset(
        named name: String,
        verticalBand: (start: Double, end: Double) = (start: 0.18, end: 0.55),
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let extents = compactCardPlateExtents(
            from: XCUIScreen.main.screenshot(),
            verticalBand: verticalBand
        ) else {
            XCTFail("Could not detect \(name).", file: file, line: line)
            return
        }

        let minimumMargin = max(20, Int(Double(extents.imageWidth) * 0.02))
        XCTAssertGreaterThanOrEqual(
            extents.leftMargin,
            minimumMargin,
            "\(name) should keep the compact List/card leading inset.",
            file: file,
            line: line
        )
        XCTAssertGreaterThanOrEqual(
            extents.rightMargin,
            minimumMargin,
            "\(name) should keep the compact List/card trailing inset.",
            file: file,
            line: line
        )
        XCTAssertLessThan(
            Double(extents.plateWidth) / Double(extents.imageWidth),
            0.97,
            "\(name) should not render as a full-width compact plate.",
            file: file,
            line: line
        )
    }

    @MainActor
    private func compactCardPlateExtents(
        from screenshot: XCUIScreenshot,
        verticalBand: (start: Double, end: Double)
    ) -> (imageWidth: Int, plateWidth: Int, leftMargin: Int, rightMargin: Int)? {
        guard let image = UIImage(data: screenshot.pngRepresentation),
              let cgImage = image.cgImage
        else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        )

        let didDraw = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: bitmapInfo.rawValue
            ) else {
                return false
            }

            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didDraw else {
            return nil
        }

        let scanStartY = max(0, Int(Double(height) * verticalBand.start))
        let scanEndY = min(height, Int(Double(height) * verticalBand.end))
        guard scanEndY > scanStartY else {
            return nil
        }
        let darkPixelThreshold = max(8, Int(Double(scanEndY - scanStartY) * 0.12))
        var detectedColumns: [Int] = []

        for x in 0..<width {
            var darkPixelCount = 0
            for y in scanStartY..<scanEndY {
                let offset = (y * width + x) * bytesPerPixel
                let red = pixels[offset]
                let green = pixels[offset + 1]
                let blue = pixels[offset + 2]
                let luminance = (Int(red) + Int(green) + Int(blue)) / 3
                let channelSpread = Int(max(red, green, blue)) - Int(min(red, green, blue))

                if luminance >= 18, luminance <= 72, channelSpread <= 24 {
                    darkPixelCount += 1
                }
            }

            if darkPixelCount >= darkPixelThreshold {
                detectedColumns.append(x)
            }
        }

        guard let left = detectedColumns.min(), let right = detectedColumns.max() else {
            return nil
        }

        return (
            imageWidth: width,
            plateWidth: right - left + 1,
            leftMargin: left,
            rightMargin: width - right - 1
        )
    }

    private struct ArtworkPreviewPixelSummary {
        let previewPixels: Int
        let placeholderPixels: Int
    }

    @MainActor
    private func seededEpisodeRow(in app: XCUIApplication) -> XCUIElement {
        episodeListRow(Self.seededEpisodeRowIdentifier, in: app)
    }

    @MainActor
    private func episodePlaybackControl(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "Episode Playback Control").firstMatch
    }

    @MainActor
    private func liveAdAnalysisEpisodeRow(in app: XCUIApplication) -> XCUIElement {
        episodeListRow(Self.liveAdAnalysisEpisodeRowIdentifier, in: app)
    }

    @MainActor
    private func seededExtraEpisodeRow(in app: XCUIApplication, index: Int) -> XCUIElement {
        episodeListRow("episode-row-ui-test-extra-episode-\(index)", in: app)
    }

    @MainActor
    private func seededCompletedEpisodeRow(in app: XCUIApplication) -> XCUIElement {
        episodeListRow(Self.seededCompletedEpisodeRowIdentifier, in: app)
    }

    @MainActor
    private func openTranscriptOptionsMenu(in app: XCUIApplication) {
        let menuButton = app.buttons["Transcript Options"]
        assertExists(menuButton, named: "Transcript Options menu button")
        menuButton.tap()
    }

    @MainActor
    private func dismissTranscriptOptionsMenu(in app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
    }

    @MainActor
    private func dismissContextualMenu(in app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
    }

    @MainActor
    private func seededSubscriptionRow(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: Self.seededSubscriptionRowIdentifier).firstMatch
    }

    /// A Library show's link, as a list row or grid tile; its value carries
    /// the show's new-episode count.
    @MainActor
    private func libraryShow(_ rowIdentifier: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: rowIdentifier).firstMatch
    }

    /// The Library's `Library List` or `Library Grid` container.
    @MainActor
    private func libraryContainer(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Picks a Library View Options entry, opening `submenu` first for the
    /// entries that sit in one (Sort By). Entries match by label only: the
    /// menu button's value names the current layout.
    @MainActor
    private func chooseLibraryViewOption(
        _ title: String,
        inSubmenu submenu: String? = nil,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let menu = app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "Library View Options", "View Options")
        ).firstMatch
        assertHittable(menu, named: "Library View Options menu", file: file, line: line)
        menu.tap()
        if let submenu {
            // A menu-style picker's entry shows its current choice after the title.
            let submenuEntry = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", submenu)).firstMatch
            assertHittable(submenuEntry, named: "\(submenu) submenu", file: file, line: line)
            submenuEntry.tap()
        }
        let option = app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        assertHittable(option, named: "\(title) view option", file: file, line: line)
        option.tap()
        XCTAssertTrue(
            option.absentOrWait(timeout: 5),
            "View Options should close after choosing \(title)",
            file: file,
            line: line
        )
    }

    @MainActor
    private func assertSeededNewEpisodeValues(
        aardvark: XCUIElement,
        mainShow: XCUIElement,
        zephyr: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        assertNewEpisodeValue(of: aardvark, is: "1 new episode", named: "Aardvark", file: file, line: line)
        assertNewEpisodeValue(of: mainShow, is: "3 new episodes", named: "UI Test Show", file: file, line: line)
        // The spoken value keeps the full count the 99+ badge caps.
        assertNewEpisodeValue(of: zephyr, is: "120 new episodes", named: "Zephyr", file: file, line: line)
    }

    /// Badges off (or nothing new) leaves the link's value empty.
    @MainActor
    private func assertNewEpisodeValue(
        of show: XCUIElement,
        is expected: String,
        named name: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        assertExists(show, named: "\(name) Library show", file: file, line: line)
        XCTAssertTrue(
            waitUntil { (show.value as? String ?? "") == expected },
            "\(name) should read \"\(expected)\", got \"\(show.value as? String ?? "nil")\"",
            file: file,
            line: line
        )
    }

    /// Whether `tiles` sit side by side in one grid row, in the given order,
    /// within the window's width.
    @MainActor
    private func libraryTilesShareRow(_ tiles: [XCUIElement], in app: XCUIApplication) -> Bool {
        guard tiles.allSatisfy(\.exists) else {
            return false
        }
        let frames = tiles.map(\.frame)
        let window = app.windows.firstMatch.frame
        let isOneRow = frames.allSatisfy { abs($0.minY - frames[0].minY) < 4 }
        let isInsideWindow = frames.allSatisfy { $0.minX >= window.minX && $0.maxX <= window.maxX }
        let isOrdered = zip(frames, frames.dropFirst()).allSatisfy { $0.maxX <= $1.minX }
        return isOneRow && isInsideWindow && isOrdered
    }

    /// Polls `condition` for layout that settles through an animation, such
    /// as a grid reorder or a rotation, rather than an element appearing.
    @MainActor
    private func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !condition() {
            guard Date.now < deadline else {
                return false
            }
            usleep(250_000)
        }
        return true
    }

    @MainActor
    private func pullDownToSearch(in app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    @MainActor
    private func pullToRefresh(_ list: XCUIElement) {
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    /// The copy and icon label a degraded feed shows on its row, tile, or
    /// podcast page (`FeedHealthStatus`, `SubscriptionRowView`).
    private static let feedProblemPhrases = [
        "Last refresh had problems",
        "Hasn't refreshed since",
        "Refresh has never succeeded"
    ]

    @MainActor
    private func assertNoFeedProblems(
        in app: XCUIApplication,
        named name: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for phrase in Self.feedProblemPhrases {
            let flagged = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", phrase))
            XCTAssertEqual(
                flagged.count,
                0,
                "\(name) should not show \"\(phrase)\": \(flagged.allElementsBoundByIndex.map(\.label))",
                file: file,
                line: line
            )
        }
    }

    /// Rows spin with a "Refreshing" label while their feed is in flight.
    @MainActor
    private func assertNoRefreshInFlight(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        assertDoesNotExist(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", "Refreshing"))
                .firstMatch,
            named: "a refreshing row",
            timeout: 60,
            file: file,
            line: line
        )
    }

    private func requireArtifactPath(environmentKey: String) throws -> String {
        guard let path = optionalEnvironmentValue(environmentKey)
        else {
            throw XCTSkip("Set \(environmentKey) to run the saved live Worker ad-analysis transcript screenshot smoke.")
        }
        guard FileManager.default.fileExists(atPath: path) else {
            throw XCTSkip("Saved live Worker ad-analysis artifact is missing at \(path).")
        }
        return path
    }

    private func optionalEnvironmentValue(_ environmentKey: String) -> String? {
        let environment = ProcessInfo.processInfo.environment
        let environmentValues = [
            environment[environmentKey],
            environment["TEST_RUNNER_\(environmentKey)"]
        ]
        return environmentValues
            .compactMap({ $0?.trimmingCharacters(in: .whitespacesAndNewlines) })
            .first(where: { !$0.isEmpty })
    }

    /// On the iOS 27.2 simulator UIKit cancels about one complete interactive
    /// pop in twenty for the same touch input, so a cancelled swipe is tried
    /// again, three swipes in all. It is retried only while the pushed
    /// screen's Back button is still there: on the screen below, the same drag
    /// would swipe a list row.
    @MainActor
    private func edgeSwipeBack(
        in app: XCUIApplication,
        untilVisible destination: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.5))
        let backButton = isSectionRail(in: app) ? app.buttons["BackButton"] : app.navigationBars.buttons["BackButton"]
        start.press(forDuration: 0.05, thenDragTo: end)
        var attempt = 1
        while attempt < 3, !destination.waitForExistence(timeout: 5), backButton.exists {
            attempt += 1
            XCTContext.runActivity(named: "Edge-swipe pop cancelled by UIKit, attempt \(attempt)") { _ in
                start.press(forDuration: 0.05, thenDragTo: end)
            }
        }
        assertExists(destination, named: "screen below after edge-swipe Back", file: file, line: line)
    }

    @MainActor
    private func assertNowPlayingOverlay(in app: XCUIApplication) {
        let overlay = nowPlayingOverlay(in: app)
        assertExists(overlay, named: "Now Playing overlay")
        // Gestures sent while the card is still sliding in are lost, so wait
        // for its frame to settle.
        var frame = overlay.frame
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            guard overlay.exists else { return }
            let next = overlay.frame
            if next == frame { return }
            frame = next
        }
    }

    /// Waits for Now Playing's pager to show `title` ("Artwork", "Chapters",
    /// "Transcript"); the indicator's value reads e.g. "Transcript, 3 of 3".
    @MainActor
    private func assertNowPlayingPage(
        _ title: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let indicator = app.descendants(matching: .any)["Now Playing Page Indicator"].firstMatch
        let onPage = NSPredicate(format: "value BEGINSWITH %@", "\(title),")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: onPage, object: indicator)], timeout: 10),
            .completed,
            "Now Playing should show the \(title) page; indicator value: \(String(describing: indicator.value))",
            file: file,
            line: line
        )
    }

    @MainActor
    private func openCurrentEpisodeDetailFromNowPlaying(in app: XCUIApplication) {
        let overlay = nowPlayingOverlay(in: app)
        assertExists(overlay, named: "Now Playing overlay before opening episode detail")
        let titleButton = overlay.buttons["Now Playing Episode Title"].firstMatch
        assertHittable(titleButton, named: "Now Playing episode title button")
        titleButton.tap()
        assertExists(
            episodePlaybackControl(in: app),
            named: "episode detail after tapping Now Playing title",
            timeout: 10
        )
    }

    @MainActor
    private func openPodcastPlaybackSettings(in app: XCUIApplication) {
        let actionsButton = app.buttons["Podcast Actions"]
        assertHittable(actionsButton, named: "podcast actions menu")
        actionsButton.tap()
        let playbackSettings = app.buttons["Playback Settings…"]
        assertHittable(playbackSettings, named: "Playback Settings menu action")
        playbackSettings.tap()
        assertScreen("Playback Settings", named: "podcast playback settings sheet", in: app)
    }

    /// A swipe on the sheet is a flick whose detent UIKit reads from the
    /// release velocity, so it can settle back at medium; a grabber tap
    /// always moves to the next detent.
    @MainActor
    private func expandSheetToLargeDetent(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let grabber = app.buttons["Sheet Grabber"]
        assertHittable(grabber, named: "sheet grabber", timeout: 60, file: file, line: line)
        if grabber.value as? String != Self.largeDetentGrabberValue {
            grabber.tap()
        }
        assertValue(
            of: grabber,
            becomes: Self.largeDetentGrabberValue,
            named: "sheet grabber at the large detent",
            timeout: 60,
            file: file,
            line: line
        )
    }

    @MainActor
    private func replaceText(in field: XCUIElement, with replacement: String, app: XCUIApplication) {
        assertHittable(field, named: "duration field to replace")
        bringClear(field, tapPoint: CGVector(dx: 0.99, dy: 0.5), in: app)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        let existingValue = (field.value as? String) ?? ""
        field.typeText(String(
            repeating: XCUIKeyboardKey.delete.rawValue,
            count: existingValue.count + 2
        ))
        field.typeText(replacement)
    }

    @MainActor
    private func openEpisodeDetailFromContextMenu(
        _ row: XCUIElement,
        in app: XCUIApplication,
        named name: String,
        expectsGoToShow: Bool = true,
        detectAdsTitle: String = "Detect Ads",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        assertExists(row, named: "\(name) row", file: file, line: line)
        row.press(forDuration: 1.2)

        let detailsAction = app.buttons["Go to Episode"]
        assertExists(detailsAction, named: "\(name) details context action", file: file, line: line)
        if expectsGoToShow {
            assertExists(
                app.buttons["Go to Show"],
                named: "\(name) Go to Show context action",
                file: file,
                line: line
            )
        } else {
            assertDoesNotExist(
                app.buttons["Go to Show"],
                named: "\(name) duplicate Go to Show context action",
                file: file,
                line: line
            )
        }
        // The shared row menu carries these actions on every surface; there
        // is no queue to add to.
        assertDoesNotExist(
            app.buttons["Play Next"].firstMatch,
            named: "\(name) Play Next context action",
            file: file,
            line: line
        )
        assertExists(
            app.buttons[detectAdsTitle].firstMatch,
            named: "\(name) \(detectAdsTitle) context action",
            file: file,
            line: line
        )
        assertExists(
            app.buttons["Download"].firstMatch,
            named: "\(name) Download context action",
            file: file,
            line: line
        )
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name) context preview"
        attachment.lifetime = .keepAlways
        add(attachment)

        detailsAction.tap()
        assertExists(app.buttons["Play Episode"], named: "\(name) episode detail", file: file, line: line)
        assertDoesNotExist(nowPlayingOverlay(in: app), named: "\(name) Now Playing overlay", file: file, line: line)
    }

    /// The Audio sheet's speed stepper button, "Increment" or "Decrement".
    @MainActor
    private func audioSheetSpeedButton(_ direction: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", direction)).firstMatch
    }

    @MainActor
    private func assertPlayerUtilityControlsExist(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        assertExists(app.buttons["Audio"], named: "Audio control")
        let airPlayControl = app.buttons["AirPlay"].firstMatch
        assertExists(airPlayControl, named: "AirPlay control", file: file, line: line)
        let airPlayButtonCount = app.buttons.matching(NSPredicate(format: "label == %@", "AirPlay")).count
        XCTAssertEqual(airPlayButtonCount, 1, "AirPlay should expose one accessible control", file: file, line: line)
        assertDoesNotExist(
            nowPlayingOverlay(in: app).buttons["Sleep Timer"].firstMatch,
            named: "Sleep Timer toolbar control (it lives in the Audio sheet)",
            file: file,
            line: line
        )
        assertDoesNotExist(
            nowPlayingOverlay(in: app).buttons["Up Next"].firstMatch,
            named: "Up Next control",
            file: file,
            line: line
        )

        let routeValue = (airPlayControl.value as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        XCTAssertFalse(
            routeValue.isEmpty,
            "AirPlay control should expose the current route as its accessibility value",
            file: file,
            line: line
        )
    }

    @MainActor
    private func assertPlayerUtilityControlHeightsAreBalanced(
        in app: XCUIApplication,
        tolerance: CGFloat = 8,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let overlay = nowPlayingOverlay(in: app)
        let controls = [
            (name: "Audio", element: overlay.buttons["Audio"].firstMatch),
            (name: "AirPlay", element: overlay.buttons["AirPlay"].firstMatch)
        ]

        for (name, control) in controls {
            assertExists(control, named: "\(name) control", file: file, line: line)
        }

        let heights = controls.map { $0.element.frame.height }
        let minimumHeight = heights.min() ?? 0
        let maximumHeight = heights.max() ?? 0
        let frameSummary = controls
            .map { "\($0.name)=\($0.element.frame)" }
            .joined(separator: ", ")

        XCTAssertLessThanOrEqual(
            maximumHeight - minimumHeight,
            tolerance,
            "Utility control heights should stay balanced. \(frameSummary)",
            file: file,
            line: line
        )
    }

    @MainActor
    private func assertNowPlayingControlIsReachable(
        _ element: XCUIElement,
        named name: String,
        in app: XCUIApplication,
        maxSwipes: Int = 6,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(element.existsOrWait(timeout: 5), "\(name) should exist", file: file, line: line)
        for _ in 0..<maxSwipes where !element.isHittable {
            app.swipeUp()
        }

        XCTAssertTrue(element.isHittable, "\(name) should be reachable", file: file, line: line)
    }

    @MainActor
    private func openSeededNowPlaying(in app: XCUIApplication) {
        seededShowEpisodeRow(in: app).tap()

        assertNowPlayingOverlay(in: app)
    }

    /// The seeded episode's row on its show page, scrolled into view and
    /// clear of the mini-player that floats over the list. Show-page rows
    /// play just the tapped episode, as the Inbox's did; a playlist row
    /// would also queue the rest of the playlist.
    @MainActor
    private func seededShowEpisodeRow(in app: XCUIApplication) -> XCUIElement {
        openLibrary(in: app)
        let libraryPodcast = seededSubscriptionRow(in: app)
        assertHittable(libraryPodcast, named: "seeded library podcast")
        libraryPodcast.tap()

        let row = seededEpisodeRow(in: app)
        scrollUntilExists(row, in: app)
        scrollClearOfMiniPlayer(row, in: app)
        assertHittable(row, named: "seeded show episode")
        return row
    }

    /// The mini-player and tab bar float over list content, and rows below a
    /// hero header (or tall rows at large text sizes) can start out under
    /// them; the list's bottom margin lets them scroll clear. A tap needs
    /// only the row's center clear; scrolling further collapses the
    /// mini-player, so full clearance is opt-in.
    @MainActor
    private func scrollClearOfMiniPlayer(
        _ row: XCUIElement,
        in app: XCUIApplication,
        fully: Bool = false
    ) {
        let miniPlayer = app.buttons["Open Now Playing"].firstMatch
        let tabBar = app.tabBars.firstMatch
        func overlayTop() -> CGFloat? {
            if miniPlayer.exists { return miniPlayer.frame.minY }
            if tabBar.exists { return tabBar.frame.minY }
            return nil
        }
        // A row taller than the space left can't clear; stop before its top
        // scrolls under the navigation bar.
        let highestTop = app.windows.firstMatch.frame.height * 0.25
        for _ in 0..<4 {
            let edge = fully ? row.frame.maxY : row.frame.midY
            guard let top = overlayTop(), edge > top, row.frame.minY > highestTop else { return }
            app.swipeUp()
        }
    }

    @MainActor
    private func openSeededEpisodeDetail(in app: XCUIApplication) {
        seededShowEpisodeRow(in: app).tap()

        openCurrentEpisodeDetailFromNowPlaying(in: app)
    }

    @MainActor
    private func dismissNowPlayingOverlay(in app: XCUIApplication) {
        let overlay = nowPlayingOverlay(in: app)
        assertExists(overlay, named: "expanded Now Playing overlay before dismissal")

        dragDismissNowPlayingOverlay(in: app)

        assertExists(app.buttons["Open Now Playing"], named: "mini-player after dismissing Now Playing")
        // Mid-exit the card has no valid hit point and isHittable throws;
        // let it leave the hierarchy before checking it.
        if !overlay.absentOrWait(timeout: 3) {
            XCTAssertFalse(overlay.isHittable)
        }
    }

    /// Travels the half window its window-normalized form did (0.24 to 0.74).
    @MainActor
    private func dragDismissNowPlayingOverlay(in app: XCUIApplication) {
        dragNowPlayingCard(nowPlayingOverlay(in: app), travelling: 0.50)
    }

    /// `windowFraction` is the travel of the window-normalized drag this
    /// replaces, which started at 0.24: to 0.32 is 0.08, to 0.58 is 0.34. It
    /// is now a fraction of the card's height, the window's on compact.
    @MainActor
    private func holdNowPlayingDismissDrag(
        in app: XCUIApplication,
        travelling windowFraction: CGFloat,
        holdDuration: TimeInterval,
        velocity: XCUIGestureVelocity = .slow
    ) {
        dragNowPlayingCard(
            nowPlayingOverlay(in: app),
            travelling: windowFraction,
            velocity: velocity,
            holdDuration: holdDuration
        )
    }

    @MainActor
    private func dragDismissNowPlayingOverlayFromArtwork(in app: XCUIApplication) {
        let artwork = nowPlayingArtwork(in: app)
        assertExists(artwork, named: "Now Playing artwork before dismissal")
        // Still starts on the artwork; the end is the card's own point, which
        // on the compact full-window card is the window point it was.
        let start = artwork.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.42))
        let end = nowPlayingOverlay(in: app).coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.74))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    @MainActor
    private func assertValue(
        of element: XCUIElement,
        contains expected: String,
        named name: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let value = element.value as? String ?? ""
        XCTAssertTrue(
            value.contains(expected),
            "\(name) value should contain \"\(expected)\"; got \"\(value)\"",
            file: file,
            line: line
        )
    }

    @MainActor
    private func nowPlayingOverlay(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["Now Playing"]
    }

    @MainActor
    private func finishedPlayback(in element: XCUIElement) -> XCUIElement {
        element.descendants(matching: .any)["Finished Playback"]
    }

    @MainActor
    private func nowPlayingArtwork(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["Now Playing Artwork"]
    }

    @MainActor
    private func playbackProgress(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["Playback Progress"]
    }

    @MainActor
    private func autoSkipPill(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["Skipped promo"]
    }

    @MainActor
    private func autoSkipSettingsToggle(in app: XCUIApplication) -> XCUIElement {
        app.switches["Auto-Skip Promos & Ads"].firstMatch
    }

    @MainActor
    @discardableResult
    private func waitForPlaybackElapsed(
        _ progress: XCUIElement,
        atLeast minimumElapsed: TimeInterval,
        timeout: TimeInterval,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> TimeInterval {
        waitForPlaybackElapsed(
            progress,
            matching: { $0 >= minimumElapsed },
            timeout: timeout,
            failureDescription: "Expected Playback Progress elapsed time >= \(minimumElapsed)s",
            file: file,
            line: line
        )
    }

    @MainActor
    @discardableResult
    private func waitForPlaybackElapsed(
        _ progress: XCUIElement,
        in range: Range<TimeInterval>,
        timeout: TimeInterval,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> TimeInterval {
        waitForPlaybackElapsed(
            progress,
            matching: { range.contains($0) },
            timeout: timeout,
            failureDescription: "Expected Playback Progress elapsed time in \(range.lowerBound)..<\(range.upperBound)s",
            file: file,
            line: line
        )
    }

    @MainActor
    private func waitForPlaybackElapsed(
        _ progress: XCUIElement,
        matching predicate: (TimeInterval) -> Bool,
        timeout: TimeInterval,
        failureDescription: String,
        file: StaticString,
        line: UInt
    ) -> TimeInterval {
        let deadline = Date.now.addingTimeInterval(timeout)
        var lastElapsed: TimeInterval?
        var lastValue = progress.value as? String ?? "nil"

        while Date.now < deadline {
            lastValue = progress.value as? String ?? "nil"
            if let elapsed = playbackElapsedSeconds(from: lastValue) {
                lastElapsed = elapsed
                if predicate(elapsed) {
                    return elapsed
                }
            }
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.2))
        }

        XCTFail(
            "\(failureDescription), got elapsed=\(lastElapsed.map(String.init(describing:)) ?? "nil") value=\(lastValue)",
            file: file,
            line: line
        )
        return lastElapsed ?? 0
    }

    private func playbackElapsedSeconds(from accessibilityValue: String) -> TimeInterval? {
        guard let elapsedText = accessibilityValue.components(separatedBy: " elapsed").first else {
            return nil
        }

        let parts = elapsedText.split(separator: ":").compactMap { TimeInterval(String($0)) }
        switch parts.count {
        case 2:
            return parts[0] * 60 + parts[1]
        case 3:
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        default:
            return nil
        }
    }

    private func assertEventOrder(
        _ events: [String],
        in summary: String,
        named name: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var searchStart = summary.startIndex
        for event in events {
            guard let range = summary.range(
                of: event,
                range: searchStart..<summary.endIndex
            ) else {
                XCTFail(
                    "Missing or out-of-order \(event) for \(name): \(summary)",
                    file: file,
                    line: line
                )
                return
            }
            searchStart = range.upperBound
        }
    }

    @MainActor
    private func openLibrary(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        openSection("Library", in: app, file: file, line: line)
    }

    @MainActor
    private func openGlobalSearch(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        let searchField = app.searchFields.firstMatch
        if waitForScreen("Search", in: app, timeout: 0), searchField.exists {
            return searchField
        }

        openSection("Search", in: app, file: file, line: line)
        return presentedSearchField(
            in: app,
            navigationBarTitle: "Search",
            file: file,
            line: line
        )
    }

    @MainActor
    private func presentedSearchField(
        in app: XCUIApplication,
        navigationBarTitle: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        let searchField = app.searchFields.firstMatch
        if !searchField.existsOrWait(timeout: 2) {
            let searchButtons = app.navigationBars[navigationBarTitle].buttons.matching(
                NSPredicate(format: "label == %@", "Search")
            )
            // A rail holds the screen's toolbar Search above the Search section.
            let railSearch = searchButtons.firstMatch.exists || !isSectionRail(in: app)
                ? nil
                : toolbarButton("Search", in: navigationBarTitle, of: app)
            assertExists(
                railSearch ?? searchButtons.firstMatch,
                named: "search presentation button",
                file: file,
                line: line
            )
            let searchButton = railSearch ?? searchButtons.allElementsBoundByIndex
                .filter(\.isHittable)
                .max { $0.frame.minX < $1.frame.minX }
                ?? searchButtons.firstMatch
            searchButton.tap()
        }
        assertExists(
            searchField,
            named: "search field",
            file: file,
            line: line
        )
        return searchField
    }

    @MainActor
    private func openAddByFeedURL(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let addButtons = [
            toolbarButton("Add", in: "Library", of: app),
            app.navigationBars["opencast"].buttons["Add"],
            app.buttons["Add"].firstMatch
        ]
        guard let addButton = addButtons.first(where: { $0.existsOrWait(timeout: 2) }) else {
            XCTFail("Library Add menu should exist", file: file, line: line)
            return
        }
        addButton.tap()
        tapAddByFeedURLMenuItem(in: app)
    }

    @MainActor
    private func waitForExternalTraceIfRequested(environmentKey: String) {
        guard let seconds = traceArmingSeconds(environmentKey: environmentKey), seconds > 0 else {
            return
        }

        XCTContext.runActivity(named: "Wait \(seconds)s for external trace") { _ in
            print("TRACE_ARMING \(environmentKey) \(seconds)s")
            RunLoop.current.run(until: Date.now.addingTimeInterval(seconds))
        }
    }

    private func traceArmingSeconds(environmentKey: String) -> TimeInterval? {
        if let rawSeconds = ProcessInfo.processInfo.environment[environmentKey],
           let seconds = TimeInterval(rawSeconds) {
            return seconds
        }

        let fileURL = URL(fileURLWithPath: "/tmp/\(environmentKey)")
        guard let rawSeconds = try? String(contentsOf: fileURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        else {
            return nil
        }

        return TimeInterval(rawSeconds)
    }

    private func requireLongShowNotesColdStartProbe() throws {
        let isEnabled = ProcessInfo.processInfo.environment[Self.longShowNotesColdStartProbeEnvironmentKey] == "1"
        guard isEnabled || FileManager.default.fileExists(atPath: Self.longShowNotesColdStartProbeFilePath) else {
            throw XCTSkip("Set \(Self.longShowNotesColdStartProbeEnvironmentKey)=1 to run the long show-notes cold-start probe.")
        }
    }

    private func requireManyArtworkPerformanceProbe() throws {
        let isEnabled = ProcessInfo.processInfo.environment[Self.manyArtworkPerformanceProbeEnvironmentKey] == "1"
        guard isEnabled || FileManager.default.fileExists(atPath: Self.manyArtworkPerformanceProbeFilePath) else {
            throw XCTSkip("Set \(Self.manyArtworkPerformanceProbeEnvironmentKey)=1 to run the many-artwork preview performance probe.")
        }
    }

    private func requireThisAmericanLifeReviewerPathProbe() throws {
        let isEnabled = ProcessInfo.processInfo.environment[Self.thisAmericanLifeReviewerPathProbeEnvironmentKey] == "1"
        guard isEnabled || FileManager.default.fileExists(atPath: Self.thisAmericanLifeReviewerPathProbeFilePath) else {
            throw XCTSkip("Set \(Self.thisAmericanLifeReviewerPathProbeEnvironmentKey)=1 or create \(Self.thisAmericanLifeReviewerPathProbeFilePath) to run the live This American Life reviewer-path UI tests.")
        }
    }

    @MainActor
    private func restIsScienceFirstEpisode(in app: XCUIApplication) -> XCUIElement {
        let button = app.buttons.containing(.staticText, identifier: "The Rest Is Science").firstMatch
        if button.existsOrWait(timeout: 2) {
            return button
        }

        return app.cells.containing(.staticText, identifier: "The Rest Is Science").element
    }

    @MainActor
    private func thisAmericanLifeEpisodeRow(in app: XCUIApplication) -> XCUIElement {
        let button = app.buttons.containing(.staticText, identifier: "This American Life").firstMatch
        if button.existsOrWait(timeout: 2) {
            return button
        }

        return app.cells.containing(.staticText, identifier: "This American Life").element
    }

    @MainActor
    private func openSettings(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        openSection("Settings", in: app, file: file, line: line)
    }

    @MainActor
    private func diagnosticsRow(in app: XCUIApplication, title: String, value: String) -> XCUIElement {
        let predicate = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, value)
        return app.staticTexts.matching(predicate).firstMatch
    }

    @MainActor
    private func elementContaining(label: String, in app: XCUIApplication) -> XCUIElement {
        let predicate = NSPredicate(format: "label CONTAINS %@", label)
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    @MainActor
    private func syncStatusTitle(in app: XCUIApplication) -> XCUIElement {
        let predicate = NSPredicate(
            format: "label == %@ OR label == %@ OR label == %@ OR label == %@",
            "iCloud Sync On",
            "Checking iCloud",
            "iCloud Sync Off",
            "iCloud Sync Unavailable"
        )
        return app.staticTexts.matching(predicate).firstMatch
    }

    @MainActor
    private func routePickerDestinationExists(in app: XCUIApplication) -> Bool {
        let routeLabelPredicate = NSPredicate(
            format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@ OR label CONTAINS[c] %@ OR label CONTAINS[c] %@",
            "iPad",
            "AirPods",
            "Speaker",
            "Show More"
        )
        return app.descendants(matching: .any).matching(routeLabelPredicate).firstMatch.exists
    }

    @MainActor
    private func waitForVoiceBoostProcessedFrames(
        in app: XCUIApplication,
        minProcessedFrames: Int,
        timeout: TimeInterval,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> Int {
        let diagnostics = app.descendants(matching: .any).matching(identifier: "Voice Boost Diagnostics").firstMatch
        assertExists(diagnostics, named: "Voice Boost diagnostics", timeout: timeout, file: file, line: line)

        let processedFramesAdvanced = NSPredicate { object, _ in
            guard let element = object as? XCUIElement,
                  let value = element.value as? String
            else {
                return false
            }

            return self.voiceBoostCounter("processedFrames", from: value) >= minProcessedFrames
                && self.voiceBoostCounter("timedProcessCount", from: value) > 0
                && self.voiceBoostCounter("maxProcessDurationNanoseconds", from: value) > 0
                && self.voiceBoostCounter("sourceErrors", from: value) == 0
        }
        let expectation = XCTNSPredicateExpectation(predicate: processedFramesAdvanced, object: diagnostics)
        let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
        let value = diagnostics.value as? String ?? "nil"
        XCTAssertEqual(
            result,
            .completed,
            "Expected Voice Boost processedFrames >= \(minProcessedFrames) with timing counters and sourceErrors=0, got \(value)",
            file: file,
            line: line
        )

        guard let value = diagnostics.value as? String else {
            XCTFail("Voice Boost diagnostics value should be readable", file: file, line: line)
            return 0
        }
        return voiceBoostCounter("processedFrames", from: value)
    }

    private func voiceBoostCounter(_ name: String, from diagnosticsValue: String) -> Int {
        let prefix = "\(name)="
        for component in diagnosticsValue.split(separator: ";") {
            guard component.hasPrefix(prefix) else {
                continue
            }
            return Int(component.dropFirst(prefix.count)) ?? 0
        }
        return 0
    }

    @MainActor
    private func assertElementValueNotEqual(
        _ element: XCUIElement,
        _ disallowedValue: String,
        named name: String,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let valueChanged = NSPredicate { object, _ in
            guard let element = object as? XCUIElement,
                  let value = element.value as? String
            else {
                return false
            }

            return value != disallowedValue
        }
        let expectation = XCTNSPredicateExpectation(predicate: valueChanged, object: element)
        let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(
            result,
            .completed,
            "Expected \(name) value to differ from \(disallowedValue), got \(element.value as? String ?? "nil")",
            file: file,
            line: line
        )
    }

    @MainActor
    private func assertToggle(
        _ toggle: XCUIElement,
        isOn: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let expectedValues = isOn ? ["1", "On", "true"] : ["0", "Off", "false"]
        let value = toggle.value as? String
        XCTAssertTrue(
            value.map { expectedValues.contains($0) } ?? false,
            "Expected toggle to be \(isOn ? "on" : "off"), got \(value ?? "nil")",
            file: file,
            line: line
        )
    }

    @MainActor
    private func tapToggle(
        _ toggle: XCUIElement,
        to isOn: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard !toggleValue(toggle, matches: isOn) else {
            return
        }

        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.50)).tap()
        let expectedValues = isOn ? ["1", "On", "true"] : ["0", "Off", "false"]
        let changed = NSPredicate { object, _ in
            guard let element = object as? XCUIElement,
                  let value = element.value as? String
            else {
                return false
            }
            return expectedValues.contains(value)
        }
        let expectation = XCTNSPredicateExpectation(predicate: changed, object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 3), .completed, file: file, line: line)
    }

    /// Minimizing the tab bar on scroll is opt-in (Look & Feel); the tab
    /// accessory collapses to its inline placement only with it on.
    @MainActor
    private func enableTabBarMinimizeOnScroll(in app: XCUIApplication) {
        openSettingsScreen("Look & Feel", in: app)
        let toggle = app.switches.matching(
            NSPredicate(format: "label CONTAINS %@", "Minimize Tab Bar on Scroll")
        ).firstMatch
        assertExists(toggle, named: "Minimize Tab Bar on Scroll toggle")
        scrollUntilHittable(toggle, in: app, maxSwipes: 3)
        tapToggle(toggle, to: true)
    }

    @MainActor
    private func toggleValue(_ toggle: XCUIElement, matches isOn: Bool) -> Bool {
        let expectedValues = isOn ? ["1", "On", "true"] : ["0", "Off", "false"]
        guard let value = toggle.value as? String else {
            return false
        }
        return expectedValues.contains(value)
    }

    @MainActor
    private func scrollUntilHittable(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maxSwipes: Int = 6,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for _ in 0..<maxSwipes where !element.isHittable {
            app.swipeUp()
        }

        XCTAssertTrue(element.existsOrWait(timeout: 5), file: file, line: line)
        XCTAssertTrue(element.isHittable, file: file, line: line)
        bringFrameClear(element, in: app)
    }

    @MainActor
    private func scrollUntilVisible(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maxSwipes: Int = 6,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for _ in 0..<maxSwipes where !isVisible(element, in: app) {
            app.swipeUp()
        }

        XCTAssertTrue(element.existsOrWait(timeout: 5), file: file, line: line)
        XCTAssertTrue(isVisible(element, in: app), file: file, line: line)
    }

    @MainActor
    private func isVisible(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        element.exists && !element.frame.isEmpty && app.frame.intersects(element.frame)
    }

    @MainActor
    private func scrollUntilMiniPlayerDoesNotCover(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maxSwipes: Int = 3
    ) {
        let miniPlayer = app.buttons["Open Now Playing"]
        for _ in 0..<maxSwipes where element.exists && miniPlayer.exists && element.frame.intersects(miniPlayer.frame) {
            let overlap = max(element.frame.maxY - miniPlayer.frame.minY, 0)
            let dragDistance = min(max(overlap + 12, 36), app.frame.height * 0.2)
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
            start.press(
                forDuration: 0.05,
                thenDragTo: start.withOffset(CGVector(dx: 0, dy: -dragDistance))
            )
        }
    }

    @MainActor
    private func scrollUntilExists(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maxSwipes: Int = 6,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for _ in 0..<maxSwipes where !element.exists {
            app.swipeUp()
        }

        XCTAssertTrue(element.existsOrWait(timeout: 5), file: file, line: line)
    }

    /// Scrolls back up until `element` exists. The system re-expands the tab
    /// bar on the way back up, but `scrollUntilExists` takes one swipe or
    /// several depending on how far each travels, so one swipe down does not
    /// always undo it: the list can still be mid-way with the bar minimized.
    @MainActor
    private func scrollBackUpUntilExists(
        _ element: XCUIElement,
        in app: XCUIApplication,
        named name: String,
        maxSwipes: Int = 4,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for _ in 0..<maxSwipes {
            app.swipeDown()
            if element.existsOrWait(timeout: 5) {
                return
            }
        }

        XCTFail("\(name) should exist", file: file, line: line)
    }

    /// Library playlists → the seeded Commute detail, attaching the
    /// representative screenshots.
    @MainActor
    private func walkSeededPlaylistsFromLibrary(
        in app: XCUIApplication,
        screenshotSuffix: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        openLibrary(in: app, file: file, line: line)
        assertLibraryPlaylistCount(3, in: app, file: file, line: line)
        assertDoesNotExist(
            app.buttons.matching(identifier: "Library Up Next Row").firstMatch,
            named: "Library Up Next row",
            file: file,
            line: line
        )
        attachSmokeScreenshot(named: "playlists_library_rows\(screenshotSuffix)")

        openSeededCommutePlaylist(in: app, file: file, line: line)
        scrollUntilExists(smartPlaylistRow("ui-test-episode-1", in: app), in: app, file: file, line: line)
        app.swipeDown()
        attachSmokeScreenshot(named: "playlists_detail\(screenshotSuffix)")
    }

    /// The Library lists every playlist as its own row.
    @MainActor
    private func assertLibraryPlaylistCount(
        _ expected: Int,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let rows = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "playlist-row-"))
        XCTAssertTrue(
            waitUntil { rows.count == expected },
            "The Library should list \(expected) playlists; got \(rows.count)",
            file: file,
            line: line
        )
    }

    @MainActor
    private func openLibraryPlaylists(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        openLibrary(in: app, file: file, line: line)
        assertExists(
            playlistCollectionItem(Self.commutePlaylistID, in: app),
            named: "Library playlist rows",
            file: file,
            line: line
        )
    }

    @MainActor
    private func openSeededCommutePlaylist(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let commute = playlistCollectionItem(Self.commutePlaylistID, in: app)
        assertHittable(commute, named: "Seeded Commute playlist", file: file, line: line)
        commute.tap()
        assertExists(app.navigationBars["Seeded Commute"], named: "Seeded Commute detail", file: file, line: line)
    }

    @MainActor
    private func openSeededSmartPlaylist(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let smart = playlistCollectionItem(Self.smartPlaylistID, in: app)
        assertHittable(smart, named: "Seeded Unplayed playlist", file: file, line: line)
        smart.tap()
        assertExists(app.navigationBars["Seeded Unplayed"], named: "Seeded Unplayed detail", file: file, line: line)
    }

    @MainActor
    private func smartRuleSetting(_ clause: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "Smart Rule \(clause)").firstMatch
    }

    /// Whether a Playlist Settings row shows `value`, in its label or its
    /// accessibility value.
    @MainActor
    private func smartRuleSetting(_ setting: XCUIElement, reads value: String) -> Bool {
        setting.label.contains(value) || (setting.value as? String) == value
    }

    /// A show's row in the open Shows picker, by its exact title. Episode
    /// rows that name the show carry longer labels, so they never match.
    @MainActor
    private func showsPickerRow(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// Slow swipes on the Shows picker's list until `row` can take a tap;
    /// rows far down the list load only as they scroll in. A slow swipe
    /// scrolls without picking the row it starts on.
    @MainActor
    private func scrollShowsPicker(
        toReveal row: XCUIElement,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let list = app.descendants(matching: .any).matching(identifier: "Shows Picker").firstMatch
        assertExists(list, named: "Shows picker list", file: file, line: line)
        for _ in 0..<8 where !(row.exists && row.isHittable) {
            list.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(row.exists && row.isHittable, "The picker row should scroll into reach", file: file, line: line)
    }

    /// Taps the Shows row and waits for its picker sheet.
    @MainActor
    private func openShowsPicker(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let setting = smartRuleSetting("Shows", in: app)
        assertHittable(setting, named: "Smart Rule Shows row", file: file, line: line)
        // A push or scroll still in flight would take the tap instead.
        XCTAssertTrue(waitForStableFrame(of: setting), "The Shows row should settle before the tap", file: file, line: line)
        setting.tap()
        assertExists(app.navigationBars["Shows"], named: "Shows picker sheet", file: file, line: line)
    }

    @MainActor
    private func closeShowsPicker(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let picker = app.navigationBars["Shows"]
        let done = toolbarButton("Done", in: "Shows", of: app)
        assertHittable(done, named: "Shows picker Done button", file: file, line: line)
        done.tap()
        XCTAssertTrue(picker.absentOrWait(timeout: 5), "The Shows picker should close on Done", file: file, line: line)
    }

    /// From the open Shows picker: Reorder, drag one picked show above
    /// another by its row's drag handle, then back to the checklist.
    @MainActor
    private func reorderPickedShows(
        moving feedURL: String,
        above targetFeedURL: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let reorder = app.navigationBars["Shows"].buttons["Shows Picker Reorder"]
        assertHittable(reorder, named: "Shows picker Reorder button", file: file, line: line)
        reorder.tap()
        assertExists(app.navigationBars["Play Order"], named: "Play Order list", file: file, line: line)
        let moving = app.cells.containing(.any, identifier: "shows-order-row-\(feedURL)").firstMatch
        let target = app.cells.containing(.any, identifier: "shows-order-row-\(targetFeedURL)").firstMatch
        assertExists(moving, named: "moving show's order row", file: file, line: line)
        assertExists(target, named: "target show's order row", file: file, line: line)
        XCTAssertGreaterThan(moving.frame.midY, target.frame.midY, "Picked shows should list in pick order", file: file, line: line)
        attachSmokeScreenshot(named: "playlists_shows_play_order")

        // Grab the row's own reorder handle: a press that misses it drags the
        // sheet instead. A slow drag with a hold at the end gives the list
        // time to pick the row up and settle it, which a slower runner needs.
        let handle = moving.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reorder")).firstMatch
        let targetHandle = target.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reorder")).firstMatch
        assertHittable(handle, named: "moving show's reorder handle", file: file, line: line)
        assertExists(targetHandle, named: "target show's reorder handle", file: file, line: line)
        // Drop clearly above the target row: its top edge sits on the list's
        // swap threshold and can leave the row where it was. A pickup the
        // list misses on a slow runner gets one more try.
        var moved = false
        for _ in 0..<2 where !moved {
            let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let dropOffset = target.frame.minY - 12 - handle.frame.midY
            start
                .press(
                    forDuration: 1.2,
                    thenDragTo: start.withOffset(CGVector(dx: 0, dy: dropOffset)),
                    withVelocity: .slow,
                    thenHoldForDuration: 1.0
                )
            moved = waitUntil { moving.frame.midY < target.frame.midY }
        }
        XCTAssertTrue(moved, "The dragged show should move above its target", file: file, line: line)
        attachSmokeScreenshot(named: "playlists_shows_play_order_moved")

        let pickShows = app.navigationBars["Play Order"].buttons["Shows Picker Reorder"]
        assertHittable(pickShows, named: "Play Order Pick Shows button", file: file, line: line)
        pickShows.tap()
        assertExists(app.navigationBars["Shows"], named: "Shows checklist after reordering", file: file, line: line)
    }

    @MainActor
    private func smartPlaylistRow(_ episodeID: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "playlist-episode-\(episodeID)").firstMatch
    }

    /// Each Playlist Settings row exists and shows its value.
    @MainActor
    private func assertSmartRuleSettings(
        _ expected: [(clause: String, value: String)],
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for (clause, value) in expected {
            let setting = smartRuleSetting(clause, in: app)
            assertExists(setting, named: "Smart Rule \(clause) row", file: file, line: line)
            XCTAssertTrue(
                waitUntil { smartRuleSetting(setting, reads: value) },
                "The \(clause) row should read \"\(value)\"; got \"\(setting.label)\" / \"\(setting.value as? String ?? "nil")\"",
                file: file,
                line: line
            )
        }
    }

    /// Scrolls through the lazily built rows, checking each appears below the
    /// one before it whenever both are in the tree.
    @MainActor
    private func assertSmartPlaylistRows(
        _ episodeIDs: [String],
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for (index, episodeID) in episodeIDs.enumerated() {
            let row = smartPlaylistRow(episodeID, in: app)
            scrollUntilExists(row, in: app, maxSwipes: 4, file: file, line: line)
            guard index > 0 else {
                continue
            }
            let previousRow = smartPlaylistRow(episodeIDs[index - 1], in: app)
            if previousRow.exists, row.exists {
                XCTAssertLessThan(
                    previousRow.frame.midY,
                    row.frame.midY,
                    "\(episodeIDs[index - 1]) should sort above \(episodeID)",
                    file: file,
                    line: line
                )
            }
        }
    }

    /// Opens Playlist Settings from the detail's Playlist Actions menu and
    /// waits for its rows.
    @MainActor
    private func openPlaylistSettings(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // The sheet's title reuses the item's label, so it must not be
        // mistaken for a menu that stayed open.
        choosePlaylistAction("Playlist Settings", closesMenuIfStillOpen: false, in: app, file: file, line: line)
        assertExists(app.navigationBars["Playlist Settings"], named: "Playlist Settings sheet", file: file, line: line)
        let setting = smartRuleSetting("Status", in: app)
        assertHittable(setting, named: "Smart Rule Status row", file: file, line: line)
        // A tap while the sheet still slides in only lands short.
        XCTAssertTrue(waitForStableFrame(of: setting), "The rows should settle as the sheet opens", file: file, line: line)
    }

    @MainActor
    private func closePlaylistSettings(
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let sheet = app.navigationBars["Playlist Settings"]
        let done = sheet.buttons["Done"]
        assertHittable(done, named: "Playlist Settings Done button", file: file, line: line)
        done.tap()
        XCTAssertTrue(sheet.absentOrWait(timeout: 5), "Playlist Settings should close on Done", file: file, line: line)
    }

    /// Opens a Playlist Settings picker's menu and picks an option. There is no
    /// fallback tap to close the menu: a tap that lands after the menu closed
    /// could hit something under it.
    @MainActor
    private func chooseSmartRuleOption(
        _ option: String,
        forClause clause: String,
        screenshotName: String? = nil,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let setting = smartRuleSetting(clause, in: app)
        assertHittable(setting, named: "Smart Rule \(clause) row", file: file, line: line)
        // A push or scroll still in flight would take the tap instead.
        XCTAssertTrue(waitForStableFrame(of: setting), "The \(clause) row should settle before the tap", file: file, line: line)
        setting.tap()
        let item = app.buttons.matching(NSPredicate(format: "label == %@", option)).firstMatch
        guard item.existsOrWait(timeout: 5) else {
            let attachment = XCTAttachment(string: app.debugDescription)
            attachment.name = "smart_rule_menu_hierarchy"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTFail("\(option) \(clause) option not found", file: file, line: line)
            return
        }
        // The menu animates in, so wait for the option to settle.
        assertHittable(item, named: "\(option) \(clause) option", file: file, line: line)
        if let screenshotName {
            attachSmokeScreenshot(named: screenshotName)
        }
        item.tap()
        XCTAssertTrue(
            item.absentOrWait(timeout: 5),
            "The \(clause) menu should close after choosing \(option)",
            file: file,
            line: line
        )
        XCTAssertTrue(
            waitUntil { smartRuleSetting(setting, reads: option) },
            "The \(clause) row should read \"\(option)\"; got \"\(setting.label)\"",
            file: file,
            line: line
        )
    }

    /// A playlist's row in the Library.
    @MainActor
    private func playlistCollectionItem(_ playlistID: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "playlist-row-\(playlistID)").firstMatch
    }

    /// A collection entry found by name, for playlists whose ID the app generates.
    @MainActor
    private func playlistCollectionItem(named name: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "playlist-row-", name))
            .firstMatch
    }

    /// Names a playlist in the New Playlist sheet, optionally picks a color by
    /// its title, and creates it.
    @MainActor
    private func submitNewPlaylistSheet(
        name: String,
        color: String?,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let sheet = app.navigationBars["New Playlist"]
        assertExists(sheet, named: "New Playlist sheet", file: file, line: line)
        let field = app.textFields["New Playlist Name"]
        let createButton = sheet.buttons["Create"]
        assertExists(createButton, named: "New Playlist Create button", file: file, line: line)
        XCTAssertFalse(createButton.isEnabled, "Create should stay disabled without a name", file: file, line: line)

        if let color {
            let swatch = app.buttons["Playlist Color \(color)"]
            assertHittable(swatch, named: "New Playlist \(color) color", file: file, line: line)
            swatch.tap()
            XCTAssertTrue(waitUntil { swatch.isSelected }, "\(color) should be selected", file: file, line: line)
        }

        if (field.value(forKey: "hasKeyboardFocus") as? Bool) != true {
            field.tap()
        }
        field.typeText(" ")
        XCTAssertFalse(createButton.isEnabled, "Create should stay disabled for a blank name", file: file, line: line)
        field.typeText(XCUIKeyboardKey.delete.rawValue)
        field.typeText(name)
        XCTAssertTrue(
            waitUntil { createButton.isEnabled },
            "Create should enable once the name has a character",
            file: file,
            line: line
        )
        createButton.tap()
        XCTAssertTrue(sheet.absentOrWait(timeout: 5), "New Playlist sheet should close", file: file, line: line)
    }

    /// True once two frame reads 300 ms apart agree, so a tap is not aimed
    /// at a control that a keyboard or sheet animation is still moving.
    @MainActor
    private func waitForStableFrame(of element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        var frame = element.frame
        while Date.now < deadline {
            usleep(300_000)
            let nextFrame = element.frame
            if nextFrame == frame {
                return true
            }
            frame = nextFrame
        }
        return false
    }

    /// Picks an item from the playlist detail's Playlist Actions menu. The
    /// query is type-agnostic, and a miss attaches the hierarchy.
    @MainActor
    private func choosePlaylistAction(
        _ title: String,
        closesMenuIfStillOpen: Bool = true,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let menu = app.buttons.matching(identifier: "Playlist Actions").firstMatch
        assertHittable(menu, named: "Playlist Actions menu", file: file, line: line)
        menu.tap()
        let item = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", title))
            .firstMatch
        guard item.existsOrWait(timeout: 5) else {
            let attachment = XCTAttachment(string: app.debugDescription)
            attachment.name = "playlist_actions_menu_hierarchy"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTFail("\(title) Playlist Actions item not found", file: file, line: line)
            return
        }
        item.tap()
        // Delete Playlist's confirmation reuses the item's label, so it must
        // not be mistaken for a menu that stayed open.
        if closesMenuIfStillOpen, !item.absentOrWait(timeout: 2) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        }
    }

    @MainActor
    private func nowPlayingSourcePill(in app: XCUIApplication) -> XCUIElement {
        nowPlayingOverlay(in: app).buttons.matching(identifier: Self.nowPlayingSourceIdentifier).firstMatch
    }

    /// On the pinned iPhone the pill sits in the status slot that leads the
    /// card, above the episode title.
    @MainActor
    @discardableResult
    private func assertNowPlayingSourcePill(
        reads expectedLabel: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        let pill = nowPlayingSourcePill(in: app)
        assertHittable(pill, named: "Now Playing source pill", file: file, line: line)
        XCTAssertEqual(pill.label, expectedLabel, "Now Playing source pill label", file: file, line: line)
        let title = nowPlayingOverlay(in: app).buttons["Now Playing Episode Title"].firstMatch
        assertExists(title, named: "Now Playing episode title", file: file, line: line)
        XCTAssertLessThanOrEqual(
            pill.frame.maxY,
            title.frame.minY,
            "The source pill should sit above the episode title; pill \(pill.frame), title \(title.frame)",
            file: file,
            line: line
        )
        return pill
    }

    @MainActor
    private func assertNowPlayingTitle(
        reads expectedTitle: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let title = nowPlayingOverlay(in: app).buttons["Now Playing Episode Title"].firstMatch
        assertExists(title, named: "Now Playing episode title", file: file, line: line)
        XCTAssertTrue(
            waitUntil { title.label == expectedTitle },
            "Now Playing title should read \"\(expectedTitle)\"; got \"\(title.label)\"",
            file: file,
            line: line
        )
    }

    /// Polls, unlike `assertValue(of:contains:named:)`: the source values
    /// follow the queue and playlist stores after the element already exists.
    @MainActor
    private func assertValue(
        of element: XCUIElement,
        becomes expected: String,
        named name: String,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            waitUntil(timeout: timeout) { (element.value as? String) == expected },
            "\(name) value should read \"\(expected)\"; got \"\(element.value as? String ?? "nil")\"",
            file: file,
            line: line
        )
    }

    @MainActor
    private func tapPlaylistPlay(
        _ playlistID: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // The detail has no Play button; Play lives on the Library row's
        // context menu.
        tapBackButton(in: app)
        assertExists(app.navigationBars["Library"], named: "Library before Play", file: file, line: line)
        let row = playlistCollectionItem(playlistID, in: app)
        assertHittable(row, named: "playlist row before Play", file: file, line: line)
        row.press(forDuration: 1.2)
        let play = app.buttons.matching(NSPredicate(format: "label == %@", "Play")).firstMatch
        assertHittable(play, named: "playlist row Play menu item", file: file, line: line)
        play.tap()
    }
}

extension XCTestCase {
    @MainActor
    func tapAddByFeedURLMenuItem(in app: XCUIApplication) {
        // A toolbar menu item may not carry its identifier, so the label counts too.
        let menuItem = app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "Add by Feed URL", "Add by Feed URL…")
        ).firstMatch
        if menuItem.existsOrWait(timeout: 5) {
            menuItem.tap()
        }
    }

    @MainActor
    func subscribeInAddByFeedURL(typing feedURL: String? = nil, in app: XCUIApplication, timeout: TimeInterval = 60) {
        let field = app.textFields["RSS Feed URL"]
        XCTAssertTrue(field.existsOrWait(timeout: 10), "Add by Feed URL field should exist")
        if let feedURL {
            field.tap()
            field.typeText(feedURL + "\n")
        }
        let subscribe = app.buttons["Podcast Preview Subscribe"]
        let subscribeEnabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: subscribe)
        XCTAssertEqual(XCTWaiter.wait(for: [subscribeEnabled], timeout: timeout), .completed, "Subscribe should follow the feed read")
        subscribe.tap()
        XCTAssertTrue(app.buttons["Go to Show"].existsOrWait(timeout: timeout), "Go to Show should follow the subscription")
    }

    @MainActor
    func goToShowFromAddByFeedURL(in app: XCUIApplication) {
        app.buttons["Go to Show"].tap()
        XCTAssertTrue(
            app.textFields["RSS Feed URL"].waitForNonExistence(timeout: 10),
            "Add by Feed URL should close on Go to Show"
        )
    }
}
