import SwiftUI

/// Home screen (design 6a): drop zone on top, "Recent" task list below.
/// Clicking an editable video reopens the editor; a done task reveals in Finder.
@MainActor
struct HomeView: View {
    @Bindable var model: AppModel
    @Binding var showingImporter: Bool
    /// Videos picked with ⌘-click (toggle) or ⇧-click (range).
    @State private var selection: Set<VideoItem.ID> = []
    /// Where a ⇧-click range starts: the last row clicked without ⇧.
    @State private var anchorID: VideoItem.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            DropZone { showingImporter = true }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 12) {
                    SectionLabel(text: "Recent")
                    Spacer()
                    if !selectedItems.isEmpty {
                        selectionBar
                            .transition(.opacity)
                    }
                }
                .frame(height: 26)
                .padding(.bottom, 4)
                .animation(.easeOut(duration: 0.15), value: selectedItems.isEmpty)
                if model.sidebarEntries.isEmpty {
                    VStack(spacing: 4) {
                        Image(systemName: "film.stack")
                            .font(.system(size: 22))
                            .foregroundStyle(Theme.textSecondary.opacity(0.55))
                            .padding(.bottom, 6)
                        Text("Nothing here yet")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                        Text("Videos you add and finished exports will show up here.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary.opacity(0.8))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, 30)   // optical centering against the label above
                } else {
                    entryList
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 30)
        .padding(.top, 6)
        .padding(.bottom, 30)
        // A click on empty space anywhere on the home screen deselects. Rows
        // and buttons handle their own clicks first, so this only sees
        // clicks that landed on nothing else.
        .contentShape(Rectangle())
        .onTapGesture { selection = [] }
    }

    private var entryList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(model.sidebarEntries) { entry in
                    switch entry {
                    case .video(let item):
                        VideoRow(item: item, selected: selection.contains(item.id),
                                 onDelete: { model.remove(item) }, onCancel: { model.cancel(item) })
                            .onTapGesture { click(item) }
                            .contextMenu {
                                if item.isBusy {
                                    Button("Cancel") { model.cancel(item) }
                                } else if item.isFailed {
                                    Button("Remove") { model.remove(item) }
                                } else {
                                    Button("Edit") { model.openEditor(item) }
                                    Button("Remove") { model.remove(item) }
                                }
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    case .task(let record):
                        TaskRow(record: record)
                            .onTapGesture {
                                selection = []
                                model.reveal(record)
                            }
                            .contextMenu {
                                Button("Reveal in Finder") { model.reveal(record) }
                                Button("Clear from list") { model.removeRecord(record) }
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
            // A finished job (or a removed row) slides/fades rather than popping —
            // the one animated cue that ties list changes to what just happened.
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.sidebarEntries.map(\.id))
        }
        // Rows that started exporting or were removed drop out of the selection.
        .onChange(of: selectableIDs) { selection.formIntersection(selectableIDs) }
    }

    /// Videos in list order that can be picked: not exporting, not failed.
    private var selectableItems: [VideoItem] {
        model.sidebarEntries.compactMap {
            if case .video(let item) = $0, !item.isBusy, !item.isFailed { return item }
            return nil
        }
    }

    private var selectableIDs: Set<VideoItem.ID> { Set(selectableItems.map(\.id)) }

    private var selectedItems: [VideoItem] {
        selectableItems.filter { selection.contains($0.id) }
    }

    /// Plain click opens the editor (as before); ⌘ toggles a row in the
    /// selection; ⇧ selects every pickable video between the anchor and here.
    private func click(_ item: VideoItem) {
        // A failed row has nothing to edit — its error is surfaced by
        // hovering "Failed" instead of by opening the (irrelevant) editor.
        guard !item.isBusy, !item.isFailed else { return }
        let flags = NSEvent.modifierFlags
        if flags.contains(.shift), let anchorID,
           let from = selectableItems.firstIndex(where: { $0.id == anchorID }),
           let to = selectableItems.firstIndex(where: { $0.id == item.id }) {
            let range = selectableItems[min(from, to)...max(from, to)].map(\.id)
            selection.formUnion(range)
        } else if flags.contains(.command) || flags.contains(.shift) {
            if selection.contains(item.id) {
                selection.remove(item.id)
            } else {
                selection.insert(item.id)
            }
            anchorID = item.id
        } else {
            selection = []
            anchorID = item.id
            model.openEditor(item)
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 14) {
            Text("\(selectedItems.count) selected")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            Button("Remove") {
                selectedItems.forEach(model.remove)
                selection = []
            }
            .buttonStyle(LinkButtonStyle())
            Button("Edit") {
                model.openBatch(selectedItems)
                selection = []
            }
            .buttonStyle(CompactPrimaryButtonStyle())
            .keyboardShortcut(.return, modifiers: [])
        }
        // Esc deselects. A shortcut on a hidden button works wherever focus
        // is, unlike onExitCommand, which needs the list itself focused.
        .background {
            Button("") { selection = [] }
                .keyboardShortcut(.escape, modifiers: [])
                .hidden()
        }
    }
}

struct DropZone: View {
    let onClick: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onClick) {
            Text("Drop a video here, or click to browse")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hovering ? Theme.accent : Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(28)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(
                            hovering ? Theme.accent : Color(hex: 0xC4C6CF),
                            style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering ? 1.005 : 1)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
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
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .frame(width: 52, height: 34)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct VideoRow: View {
    let item: VideoItem
    var selected = false
    let onDelete: () -> Void
    let onCancel: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 14) {
            RowThumb(poster: item.poster)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(metaText)
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(item.isFailed ? Theme.dangerText : Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 4)
        .background(selected ? Theme.accentDim
                    : hovering && !item.isBusy && !item.isFailed ? Theme.inset.opacity(0.45) : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .animation(.easeOut(duration: 0.12), value: hovering)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.panelBorder).frame(height: 1)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    // Shown for idle/running alike so size/resolution/fps stay visible while
    // a conversion is in progress, not just before/after. A failed row shows
    // the error itself here instead — tooltips are too easy to miss (and
    // flaky over rows whose hover state re-renders them), so the message is
    // just visible, no hover required.
    private var metaText: String {
        if case .loadingMetadata = item.state { return "Reading…" }
        if case .failed(let message) = item.state {
            return message.split(separator: "\n").last.map(String.init) ?? message
        }
        let m = item.metadata
        return "\(m.fileSizeText) · \(m.resolutionText) · \(m.fpsText) · \(m.durationText)"
    }

    @ViewBuilder
    private var trailing: some View {
        switch item.state {
        case .running(let progress):
            // Progress bar + percent on one line (percent gets its own fixed-width,
            // non-wrapping slot); speed/ETA sits right-aligned underneath.
            HStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 10) {
                    BarProgress(value: progress.fraction)
                        .frame(width: 110)
                    Text("\(Int(progress.fraction * 100))%")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 34, alignment: .trailing)
                        .fixedSize()
                }
                if let detail = progress.detailText {
                    Text(detail)
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize()
                }
            }
                // Appears on row hover: the progress bar and percent slide
                // left to make room while the × scales/fades in.
                if hovering {
                    CancelButton(action: onCancel, help: "Cancel export")
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: hovering)
        case .queued:
            HStack(spacing: 10) {
                Text("Queued")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                // Cancel (not delete): drops it from the batch but keeps the row.
                CancelButton(action: onCancel, help: "Take out of the queue")
            }
        case .cancelled:
            HStack(spacing: 10) {
                Text("Cancelled")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                deleteButton
            }
        case .failed(let message):
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    // Single symbol rather than a Text("!") over a Circle —
                    // the glyph is centered in its badge by design, instead
                    // of depending on font metrics lining up with a frame.
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white, Theme.danger)
                    Text("Failed")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.dangerText)
                }
                // Without an explicit content shape, an HStack only hit-tests
                // the union of its children's own glyph/shape bounds — the
                // gaps between them (and any padding) fall through, so a
                // hover in those spots never reaches the tooltip. A solid
                // rectangle over the whole row makes hovering anywhere in it
                // reliably trigger the tooltip.
                .contentShape(Rectangle())
                .help(message)
                deleteButton
            }
        default:
            // Not yet exported — offer a direct way to discard it from the list.
            deleteButton
        }
    }

    private var deleteButton: some View {
        DeleteButton(action: onDelete)
    }
}

/// × that cancels an export (running or queued) without removing the row.
private struct CancelButton: View {
    let action: () -> Void
    let help: String
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovering ? Theme.dangerText : Theme.textSecondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering ? 1.1 : 1)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .help(help)
    }
}

private struct DeleteButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "trash")
                .font(.system(size: 12))
                .foregroundStyle(hovering ? Theme.dangerText : Theme.textSecondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering ? 1.1 : 1)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .help("Remove from list")
    }
}

struct TaskRow: View {
    let record: TaskRecord
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 14) {
            RowThumb(poster: record.poster)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.output.lastPathComponent)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(metaText)
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    if let pct = record.sizeChangeText {
                        SizeChangeBadge(text: pct)
                    }
                }
            }
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                Circle()
                    .fill(Theme.success)
                    .frame(width: 6, height: 6)
                    .scaleEffect(hovering ? 1.3 : 1)
                Text(hovering ? "Reveal in Finder" : "Done")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(hovering ? Theme.accent : Theme.success)
                    .contentTransition(.opacity)
            }
            .animation(.easeOut(duration: 0.12), value: hovering)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 4)
        .background(hovering ? Theme.inset.opacity(0.45) : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .animation(.easeOut(duration: 0.12), value: hovering)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.panelBorder).frame(height: 1)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    // Skips resolution/fps for audio-only exports, where they're unavailable ("—").
    private var metaText: String {
        var parts = [record.sizeText]
        if record.resolutionText != "—" { parts.append(record.resolutionText) }
        if record.fpsText != "—" { parts.append(record.fpsText) }
        return parts.joined(separator: " · ")
    }
}
