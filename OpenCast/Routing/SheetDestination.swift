import Foundation

enum SheetDestination: Identifiable {
    case addByFeedURL(onGoToShow: (String) -> Void)
    case analysisKeyRequired(AnalysisKeyRequiredRequest)
    case episodeDiagnostics(episodeID: String)
    case helpTopic(id: String)
    case importOPMLFile(URL)
    case nukeConfirmation
    case onboarding
    case podcastPreview(PodcastPreviewRequest, PodcastPreviewPresenter)
    case podcastPlaybackSettings(feedURL: String)
    case podcastDownloadSettings(feedURL: String)
    case transcriptRecap(episodeID: String, kind: TranscriptRecapWindowKind, playhead: TimeInterval)
    case transcriptAsk(episodeID: String)

    /// Whether a route opened from outside the app may dismiss this sheet.
    /// Onboarding has to be finished, and dismissing an import cancels it.
    var yieldsToOpenedRoute: Bool {
        switch self {
        case .onboarding, .importOPMLFile:
            false
        default:
            true
        }
    }

    var id: String {
        switch self {
        case .addByFeedURL:
            "addByFeedURL"
        case .analysisKeyRequired(let request):
            "analysisKeyRequired-\(request.id.uuidString)"
        case .episodeDiagnostics(let episodeID):
            "episodeDiagnostics-\(episodeID)"
        case .helpTopic(let id):
            "helpTopic-\(id)"
        case .importOPMLFile(let url):
            "importOPMLFile-\(url.absoluteString)"
        case .nukeConfirmation:
            "nukeConfirmation"
        case .onboarding:
            "onboarding"
        case .podcastPreview(let request, _):
            "podcastPreview-\(request.id.uuidString)"
        case .podcastPlaybackSettings(let feedURL):
            "podcastPlaybackSettings-\(feedURL)"
        case .podcastDownloadSettings(let feedURL):
            "podcastDownloadSettings-\(feedURL)"
        case .transcriptRecap(let episodeID, let kind, let playhead):
            "transcriptRecap-\(episodeID)-\(kind.rawValue)-\(Int(playhead))"
        case .transcriptAsk(let episodeID):
            "transcriptAsk-\(episodeID)"
        }
    }
}
