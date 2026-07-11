import SwiftUI

/// Left card: loaded videos + completed exports, newest first.
/// Clicking a video selects it for editing; clicking a finished task reveals it in Finder.
struct SidebarView: View {
    @Bindable var model: AppModel
    @Binding var showingImporter: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Recent")

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(model.sidebarEntries) { entry in
                        switch entry {
                        case .video(let item):
                            VideoRow(item: item, selected: model.selectedID == item.id)
                                .onTapGesture { model.selectedID = item.id }
                                .contextMenu {
                                    Button("Remove") { model.remove(item) }
                                }
                        case .task(let record):
                            TaskRow(record: record)
                                .onTapGesture { model.reveal(record) }
                                .contextMenu {
                                    Button("Reveal in Finder") { model.reveal(record) }
                                    Button("Clear from list") { model.removeRecord(record) }
                                }
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)

            Button {
                showingImporter = true
            } label: {
                Label("Add videos", systemImage: "plus")
            }
            .buttonStyle(LinkButtonStyle())
        }
        .frame(maxHeight: .infinity)
    }
}

private struct RowThumb: View {
    let poster: CGImage?

    var body: some View {
        Group {
            if let poster {
                Image(decorative: poster, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Theme.inset
                    Image(systemName: "film")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .frame(width: 46, height: 30)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.panelBorder, lineWidth: 1))
    }
}

struct VideoRow: View {
    let item: VideoItem
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            RowThumb(poster: item.poster)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                switch item.state {
                case .loadingMetadata:
                    Text("Reading…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                case .idle:
                    Text("\(item.metadata.fileSizeText) · \(item.metadata.durationText)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                case .running(let progress):
                    BarProgress(value: progress.fraction)
                case .failed:
                    Text("Failed")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.danger)
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            selected ? Theme.accentDim : hovering ? Theme.inset.opacity(0.7) : .clear,
            in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(selected ? Theme.accent.opacity(0.5) : .clear, lineWidth: 1))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct TaskRow: View {
    let record: TaskRecord
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            RowThumb(poster: record.poster)
            VStack(alignment: .leading, spacing: 3) {
                Text(record.output.lastPathComponent)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.green)
                    Text(record.sizeText)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                    Text("·")
                        .foregroundStyle(Theme.textSecondary)
                    Text(record.date, style: .relative)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if hovering {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            hovering ? Theme.inset.opacity(0.7) : .clear,
            in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help("Reveal in Finder")
    }
}
