import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var showingImporter = false
    @State private var dropTargeted = false

    var body: some View {
        VStack(spacing: 12) {
            header
            HStack(spacing: 12) {
                Card(padding: 12) {
                    SidebarView(model: model, showingImporter: $showingImporter)
                }
                .frame(width: 240)

                if let item = model.selectedItem {
                    Card(padding: 14) {
                        DetailView(model: model, item: item)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Card(padding: 16) {
                        ExportPanel(model: model, item: item)
                    }
                    .frame(width: 350)
                } else {
                    Card(padding: 14) {
                        EmptyStateView(showingImporter: $showingImporter)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .background(Theme.bg)
        .overlay(dropHighlight)
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.movie, .video, .audiovisualContent],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                model.addVideos(urls: urls)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            handleDrop(providers, model: model)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 30, height: 30)
            Text("VideoHub")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            if let item = model.selectedItem {
                Text(item.displayName)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
        .padding(.leading, 74)   // clears the traffic-light buttons
        .padding(.top, 10)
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

@MainActor
func handleDrop(_ providers: [NSItemProvider], model: AppModel) -> Bool {
    var accepted = false
    for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
        accepted = true
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in model.addVideos(urls: [url]) }
        }
    }
    return accepted
}

struct EmptyStateView: View {
    @Binding var showingImporter: Bool

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(
                        Theme.textSecondary.opacity(0.35),
                        style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                    .frame(width: 340, height: 180)
                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(Theme.accent)
                    Text("Drop videos anywhere")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("MP4 · MOV · MKV · WEBM · AVI")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Button("Browse Files…") { showingImporter = true }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut("o")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
