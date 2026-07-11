import AVKit
import SwiftUI

/// Center card: player on top, transport + trim underneath.
struct DetailView: View {
    @Bindable var model: AppModel
    @Bindable var item: VideoItem
    @State private var player: AVPlayer?
    @State private var currentTime: Double = 0
    @State private var isPlaying = false
    @State private var timeObserver: Any?

    var body: some View {
        VStack(spacing: 12) {
            PlayerView(player: player)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Theme.panelBorder, lineWidth: 1))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            TransportBar(
                item: item,
                currentTime: currentTime,
                isPlaying: isPlaying,
                onTogglePlay: togglePlay,
                onSeek: seek)
        }
        .onAppear { attach() }
        .onChange(of: item.id) { attach() }
        .onDisappear { detach() }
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
