import SwiftUI

/// Central palette + reusable controls for the light "Clipforge" look:
/// light gray window, white cards, blue accent, gray pills.
enum Theme {
    static let bg = Color(hex: 0xF8F9FB)
    static let card = Color.white
    static let panel = Color(hex: 0xE7E9EE) // right export column — visibly darker than left/card for contrast
    static let inset = Color(hex: 0xCFD3DC) // pill tracks / field backgrounds — darker again for stronger contrast
    static let panelBorder = Color(hex: 0xE8E9EE)
    static let controlBorder = Color(hex: 0xC7CBD3) // slightly stronger, for outlined controls on the gray bg
    static let accent = Color(hex: 0x2F58DE) // deepened slightly for stronger contrast against white
    static let accentText = Color.white
    static let accentDim = Color(hex: 0x2F58DE).opacity(0.10)
    static let textPrimary = Color(hex: 0x1F2126)
    static let textSecondary = Color(hex: 0x767A85)
    static let danger = Color(hex: 0xE24A3B)
    static let dangerText = Color(hex: 0xC24737)
    static let success = Color(hex: 0x2FA866)

    static let corner: CGFloat = 12
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

/// White rounded card — no border, no shadow. Separated from its
/// surroundings purely by the fill-color contrast against Theme.panel/bg.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.corner))
    }
}

/// White box (Remove Audio, Extract Audio rows) — a
/// lighter-weight sibling of Card for single interactive rows. No border,
/// no shadow, same reasoning as Card.
struct BorderedBox<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 9))
    }
}

/// Uppercase tracked section label ("FORMAT", "QUALITY", …).
struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.9)
            .foregroundStyle(Theme.textSecondary)
    }
}

/// A single segment inside a PillRow's track: plain text, blue fill when
/// selected, no border of its own — the track background does the grouping.
struct Pill: View {
    let label: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.accentText : Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.vertical, 7)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
                .background(
                    selected ? Theme.accent : hovering ? Color.black.opacity(0.045) : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(pressed ? 0.95 : 1)
        .animation(.easeOut(duration: 0.15), value: selected)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.1), value: pressed)
        .onHover { hovering = $0 }
        // Purely visual — the Button above still owns the actual tap/action.
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
    }
}

/// Segmented-control style row: a white track holding equal-width pills, so
/// the whole group reads as one control (Format/Quality/Resolution/Frame
/// rate/audio-format all use this). White (not gray) so it pops against the
/// darker right-column panel behind it via fill-color contrast alone — no
/// border, no shadow. Fixed height so it lines up with adjacent buttons
/// (e.g. the Extract Audio save button).
struct PillRow<T: Hashable & Identifiable>: View {
    @Binding var selection: T
    let options: [T]
    let label: (T) -> String

    static var height: CGFloat { 36 }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                Pill(label: label(option), selected: option == selection) {
                    selection = option
                }
            }
        }
        .padding(4)
        .frame(height: Self.height)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 9))
    }
}

/// Big filled primary button (Export Video).
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(Theme.accentText)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                Theme.accent.opacity(configuration.isPressed ? 0.8 : 1),
                in: RoundedRectangle(cornerRadius: 10))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Small filled primary button — same blue as PrimaryButtonStyle, sized to
/// sit inline in a header row instead of spanning the full width.
struct CompactPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.accentText)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(
                Theme.accent.opacity(configuration.isPressed ? 0.8 : 1),
                in: RoundedRectangle(cornerRadius: 8))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Quiet outlined secondary button — no fill, just a hairline border.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.textPrimary.opacity(configuration.isPressed ? 0.55 : 1))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                configuration.isPressed ? Theme.inset.opacity(0.5) : .clear,
                in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Theme.controlBorder, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Borderless blue text button ("+ Add videos").
struct LinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Theme.accent.opacity(configuration.isPressed ? 0.6 : 1))
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Small colored badge for a size-change percent: green for a reduction
/// (smaller output), red for an increase — the sign tells the whole story,
/// so no extra label text is needed around it.
struct SizeChangeBadge: View {
    let text: String   // e.g. "-84%", "+12%", "±0%"

    private var color: Color {
        if text.hasPrefix("-") { return Theme.success }
        if text.hasPrefix("+") { return Theme.dangerText }
        return Theme.textSecondary
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 5))
    }
}

/// Thin accent progress bar.
struct BarProgress: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.inset)
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: max(geo.size.width * value, 4))
            }
        }
        .frame(height: 5)
        .animation(.linear(duration: 0.25), value: value)
    }
}

/// Compact field (output name, trim start/stop, numeric entry) — white like
/// the pill selectors, with a hairline border since it has no shadow to
/// separate it from whatever card/panel it sits on.
struct FieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Theme.controlBorder, lineWidth: 1))
    }
}
