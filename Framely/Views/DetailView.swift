import AVKit
import SwiftUI

/// Editor overlay sheet: no title bar — just a floating close button over the
/// top-right corner. Filename+stats/player/transport on the left, export
/// settings column on the right in its own slightly-raised panel.
@MainActor
struct EditorSheet: View {
    @Bindable var model: AppModel
    @Bindable var item: VideoItem
    /// Opens the file picker; picked videos join this editor as a batch.
    let onAddClips: () -> Void
    @State private var player: AVPlayer?
    @State private var currentTime: Double = 0
    @State private var isPlaying = false
    @State private var timeObserver: Any?
    @FocusState private var fileNameFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if model.isBatch, let index = model.batchIDs.firstIndex(of: item.id) {
                        Text("\(index + 1) of \(model.batchItems.count)")
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize()
                    }
                }
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .padding(.top, 3)
                    .padding(.bottom, 16)

                PlayerView(player: player)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 10))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                TransportBar(
                    item: item,
                    currentTime: currentTime,
                    isPlaying: isPlaying,
                    onTogglePlay: togglePlay,
                    onSeek: seek)
                    .padding(.top, 16)
                if model.isBatch {
                    ClipStrip(model: model, currentID: item.id, onAdd: onAddClips)
                        .padding(.top, 14)
                }
            }
            .padding(.top, 22)
            .padding(.leading, 24)
            .padding(.trailing, 20)
            .padding(.bottom, 20)

            ExportPanel(model: model, item: item, fileNameFocused: $fileNameFocused)
                // Reset panel-local state (Extract Audio toggle, error
                // details) when switching to a different video.
                .id(item.id)
                .padding(.horizontal, 18)
                .padding(.top, 44)   // clears the floating close button above
                .padding(.bottom, 18)
                .frame(width: 334, alignment: .top)
                .background(Theme.panel)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0, bottomLeadingRadius: 0,
                        bottomTrailingRadius: 14, topTrailingRadius: 14))
        }
        // Fills whatever size ContentView's GeometryReader gives it (so the
        // sheet tracks the app window). No scrolling in the right panel —
        // .clipped() below is the safety net if content ever runs long.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .topTrailing) {
            CloseButton { model.closeEditor() }
                .padding(14)
        }
        .clipped()
        // Swallow taps so they don't reach the dismiss backdrop, and drop the
        // file name field's cursor/focus if the click landed anywhere else in
        // the sheet — otherwise a SwiftUI tap gesture here would eat the
        // click before AppKit's normal "click elsewhere resigns first
        // responder" behavior ever sees it, leaving the field stuck focused.
        .onTapGesture { fileNameFocused = false }
        // The plain gesture above only fires for taps on otherwise-inert
        // background (padding, spacers) — a descendant control (a pill,
        // toggle, or button) claims the click first and never lets it
        // bubble up. `simultaneousGesture` recognizes alongside whatever
        // else handles the tap instead of losing to it, so clicking any
        // control elsewhere in the sheet also resigns the field.
        .simultaneousGesture(TapGesture().onEnded { fileNameFocused = false })
        .onAppear { attach() }
        .onChange(of: item.id) { attach() }
        .onDisappear { detach() }
    }

    /// "MOV · 142.5 MB · 1:20.7 · 30 fps · 1080p H.264" — the video's stats as
    /// one plain line under the title, replacing the old boxed stats card.
    private var subtitle: String {
        let m = item.metadata
        return "\(m.fileType) · \(m.fileSizeText) · \(m.durationText) · \(m.fpsText) · \(m.resolutionText) \(m.videoCodec)"
    }

    private func togglePlay() {
        guard let player else { return }
        if isPlaying {
            player.pause()
        } else {
            // Restart from the trim-in point when the playhead is outside the kept range.
            if currentTime < item.settings.trimStart || currentTime >= item.settings.trimEnd - 0.05 {
                seek(to: item.settings.trimStart)
            }
            player.play()
        }
        isPlaying.toggle()
    }

    private func seek(to seconds: Double) {
        player?.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func attach() {
        detach()
        let player = AVPlayer(url: item.url)
        self.player = player
        currentTime = 0
        isPlaying = false
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main
        ) { time in
            Task { @MainActor in
                currentTime = time.seconds
                if isPlaying, time.seconds >= item.settings.trimEnd {
                    player.pause()
                    isPlaying = false
                }
            }
        }
    }

    private func detach() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        player?.pause()
        player = nil
    }
}

/// Thumbnails of every clip in a batch, under the player: click one to
/// preview/trim it, × takes it out, + adds more through the file picker.
private struct ClipStrip: View {
    @Bindable var model: AppModel
    let currentID: VideoItem.ID
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.panelBorder).frame(height: 1)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(model.batchItems) { clip in
                        ClipThumb(
                            clip: clip,
                            selected: clip.id == currentID,
                            onSelect: { model.editingID = clip.id },
                            onRemove: { model.remove(clip) })
                    }
                    AddClipTile(action: onAdd)
                }
                // Room for the × badge that hangs off each thumb's corner.
                .padding(.top, 8)
                .padding(.horizontal, 4)
            }
            .padding(.top, 4)
        }
    }
}

private struct ClipThumb: View {
    let clip: VideoItem
    let selected: Bool
    let onSelect: () -> Void
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let poster = clip.poster {
                    Image(decorative: poster, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Theme.inset
                        Image(systemName: clip.isFailed ? "exclamationmark.triangle" : "film")
                            .font(.system(size: 13))
                            .foregroundStyle(clip.isFailed ? Theme.dangerText : Theme.textSecondary)
                    }
                }
            }
            .frame(width: 76, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Theme.accent, lineWidth: 2)
                    .padding(-3)
                    .opacity(selected ? 1 : 0))
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 17, height: 17)
                        .background(Theme.card, in: Circle())
                        .shadow(color: .black.opacity(0.15), radius: 1.5, y: 0.5)
                }
                .buttonStyle(.plain)
                .offset(x: 6, y: -6)
                .opacity(hovering ? 1 : 0)
                .help("Remove from batch")
            }
            Text(clip.url.deletingPathExtension().lastPathComponent)
                .font(.system(size: 11, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? Theme.textPrimary : Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 76, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.15), value: selected)
        .help(clip.displayName)
    }
}

private struct AddClipTile: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 76, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(
                                hovering ? Theme.accent : Color(hex: 0xC4C6CF),
                                style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                Text("Add")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Add videos to this batch")
    }
}

private struct CloseButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 26, height: 26)
                // Always has a background — there's no header bar behind it
                // anymore, so it needs to read as floating over any content.
                .background(hovering ? Theme.inset : Theme.card, in: Circle())
                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering ? 1.08 : 1)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .keyboardShortcut(.escape, modifiers: [])
    }
}

/// AVPlayerView wrapper — SwiftUI's VideoPlayer (AVKit_SwiftUI) aborts at metadata
/// init when built with the Xcode 26 SDK and run on macOS 15, so we bridge AppKit directly.
/// Controls are hidden; our TransportBar drives playback.
struct PlayerView: NSViewRepresentable {
    let player: AVPlayer?

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player {
            view.player = player
        }
    }
}
