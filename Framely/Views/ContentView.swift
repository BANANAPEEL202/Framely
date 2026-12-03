import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ContentView: View {
    @Bindable var model: AppModel
    @State private var showingImporter = false
    @State private var dropTargeted = false

    var body: some View {
        ZStack {
            VStack(spacing: 2) {
                HomeView(model: model, showingImporter: $showingImporter)
                homeFooter
            }
            .padding(.top, 20)   // clears the traffic-light buttons — no header up top anymore
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.bg)

            if let item = model.editingItem {
                editorOverlay(item: item)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: model.editingID)
        .fileImporter(
            isPresented: $showingImporter,
            // Video containers plus GIF (which we accept on drop too) — not
            // .audiovisualContent, which would offer audio files we'd then
            // silently discard.
            allowedContentTypes: [.movie, .video, .gif],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                model.addVideos(urls: urls)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            handleDrop(providers, model: model)
        }
        .overlay(dropHighlight)
        .animation(.easeOut(duration: 0.15), value: dropTargeted)
    }

    /// Logo + app name, centered at the bottom — home page only (there's no
    /// equivalent branding in the editor overlay).
    private var homeFooter: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 22, height: 22)
            Text("Framely")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
        .padding(.bottom, 14)
    }

    /// Dimmed backdrop + centered editor sheet (design 6a). The sheet pops in
    /// with a slight scale, the backdrop just fades — a subtle depth cue.
    /// Sized off the actual window bounds (via GeometryReader) so it tracks
    /// the app window instead of staying a fixed 1120×660 forever — capped at
    /// that size on a large window, shrinking down on a smaller one.
    private func editorOverlay(item: VideoItem) -> some View {
        GeometryReader { geo in
            ZStack {
                Color(hex: 0x30323B).opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { model.closeEditor() }
                    .transition(.opacity)
                EditorSheet(model: model, item: item) { showingImporter = true }
                    .frame(
                        width: min(1120, geo.size.width - 52),
                        height: min(660, geo.size.height - 52))
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    @ViewBuilder
    private var dropHighlight: some View {
        if dropTargeted {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Theme.accent, lineWidth: 2)
                .background(Theme.accent.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                .padding(6)
                .allowsHitTesting(false)
        }
    }
}

/// Resolves every dropped file first and hands them to the model in one
/// call, so a multi-file drop opens as one batch rather than N single edits.
@MainActor
func handleDrop(_ providers: [NSItemProvider], model: AppModel) -> Bool {
    let fileProviders = providers.filter {
        $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
    }
    guard !fileProviders.isEmpty else { return false }
    Task { @MainActor in
        var urls: [URL] = []
        for provider in fileProviders {
            let url: URL? = await withCheckedContinuation { cont in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in cont.resume(returning: url) }
            }
            if let url { urls.append(url) }
        }
        model.addVideos(urls: urls)
    }
    return true
}
