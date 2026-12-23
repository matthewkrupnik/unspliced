import SwiftData
import SwiftUI

struct OpenCastSystemIntegrationModifier: ViewModifier {
    @Environment(OpenCastAppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    func body(content: Content) -> some View {
        content
            .task(
                id: EntityIndexKey(
                    corpusRevision: appModel.library.episodeSearchCorpusRevision,
                    activePodcastIDs: appModel.library.activePodcastIDs
                )
            ) { await updateIndex() }
            .task(id: OpenCastPlaylistShortcutParameters(playlists: appModel.playlists.playlists)) { await updateShortcutParameters() }
    }

    private func updateIndex() async {
        await appModel.ensurePlaybackSurfaceHydrated(modelContext: modelContext)
        guard !Task.isCancelled, !OpenCastLaunchConfiguration.current.usesInMemoryStore else { return }
        if case .failed = appModel.library.state { return }
        let source = OpenCastEntityCatalog.Source(library: appModel.library)
        // A newer publication cancels this task; its own run indexes the newer library.
        guard let catalog = try? await OpenCastEntityCatalog.make(from: source), !Task.isCancelled else { return }
        await OpenCastEntityIndex.shared.update(catalog)
    }

    private func updateShortcutParameters() async {
        await appModel.ensurePlaybackSurfaceHydrated(modelContext: modelContext)
        guard !Task.isCancelled, !OpenCastLaunchConfiguration.current.usesInMemoryStore else { return }
        OpenCastShortcuts.updateAppShortcutParameters()
    }
}

private nonisolated struct EntityIndexKey: Equatable {
    let corpusRevision: Int
    let activePodcastIDs: Set<String>
}
