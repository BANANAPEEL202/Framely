import SwiftUI

/// Play button + trim range slider + In/Out/Keeps row, matching the mockup.
struct TransportBar: View {
    @Bindable var item: VideoItem
    let currentTime: Double
    let isPlaying: Bool
    let onTogglePlay: () -> Void
    let onSeek: (Double) -> Void

    private enum ActiveThumb { case start, end }
    @State private var active: ActiveThumb?

    private let thumbSize: CGFloat = 18

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                playButton
                Text(VideoMetadata.timecode(currentTime))
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 62, alignment: .leading)
                slider
                Text(VideoMetadata.timecode(item.metadata.duration))
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 62, alignment: .trailing)
            }

            HStack(spacing: 18) {
                labeledField("In", value: $item.settings.trimStart,
                             lower: 0, upper: max(item.settings.trimEnd - 0.1, 0))
                labeledField("Out", value: $item.settings.trimEnd,
                             lower: min(item.settings.trimStart + 0.1, item.metadata.duration),
                             upper: item.metadata.duration)
                HStack(spacing: 5) {
                    Text("Keeps")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                    Text(VideoMetadata.timecode(item.trimmedDuration))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                }
                Spacer()
            }
        }
    }

    private var playButton: some View {
        Button(action: onTogglePlay) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.accentText)
                .frame(width: 32, height: 32)
                .background(Theme.accent, in: Circle())
        }
        .buttonStyle(.plain)
    }

    /// Trim range slider: blue between the in/out thumbs, gray outside,
    /// thin playhead line at the current time. One gesture grabs the nearest thumb.
    private var slider: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let duration = max(item.metadata.duration, 0.001)
            let startX = CGFloat(item.settings.trimStart / duration) * width
            let endX = CGFloat(item.settings.trimEnd / duration) * width
            let playX = CGFloat(min(max(currentTime / duration, 0), 1)) * width

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.inset)
                    .frame(height: 5)
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: max(endX - startX, 0), height: 5)
                    .offset(x: startX)
                if item.metadata.duration > 0 {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Theme.textPrimary.opacity(0.55))
                        .frame(width: 2, height: 14)
                        .offset(x: playX - 1)
                }
                thumb(x: startX, grabbed: active == .start)
                thumb(x: endX, grabbed: active == .end)
            }
            .frame(height: thumbSize + 6)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if active == nil {
                            active = abs(value.startLocation.x - startX)
                                <= abs(value.startLocation.x - endX) ? .start : .end
                        }
                        let t = Double(min(max(value.location.x / width, 0), 1)) * duration
                        switch active {
                        case .start:
                            item.settings.trimStart = min(t, item.settings.trimEnd - 0.1)
                            onSeek(item.settings.trimStart)
                        case .end:
                            item.settings.trimEnd = max(t, item.settings.trimStart + 0.1)
                            onSeek(item.settings.trimEnd)
                        case nil:
                            break
                        }
                    }
                    .onEnded { _ in active = nil }
            )
        }
        .frame(height: thumbSize + 6)
    }

    private func thumb(x: CGFloat, grabbed: Bool) -> some View {
        Circle()
            .fill(.white)
            .overlay(Circle().strokeBorder(Theme.accent, lineWidth: grabbed ? 6 : 5))
            .frame(width: thumbSize, height: thumbSize)
            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
            .offset(x: min(max(x - thumbSize / 2, 0), .greatestFiniteMagnitude))
    }

    private func labeledField(_ label: String, value: Binding<Double>, lower: Double, upper: Double) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            TextField(label, value: Binding(
                get: { value.wrappedValue },
                set: { value.wrappedValue = min(max($0, lower), max(upper, lower)) }
            ), format: .number.precision(.fractionLength(0...2)))
            .textFieldStyle(FieldStyle())
            .frame(width: 64)
            Text("s")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}
