import SwiftUI

/// Central palette + reusable controls for the light "Clipforge" look:
/// light gray window, white cards, blue accent, gray pills.
enum Theme {
    static let bg = Color(hex: 0xEFF0F3)
    static let card = Color.white
    static let inset = Color(hex: 0xEDEEF1)
    static let panelBorder = Color.black.opacity(0.07)
    static let accent = Color(hex: 0x3B64F4)
    static let accentText = Color.white
    static let accentDim = Color(hex: 0x3B64F4).opacity(0.10)
    static let textPrimary = Color(hex: 0x17181A)
    static let textSecondary = Color(hex: 0x7A7F87)
    static let danger = Color(hex: 0xC93030)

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

/// White rounded card with a hairline border.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.corner)
                    .strokeBorder(Theme.panelBorder, lineWidth: 1))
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

/// A single pill: gray idle, blue when selected.
struct Pill: View {
    let label: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.accentText : Theme.textPrimary)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(
                    selected ? Theme.accent : hovering ? Theme.inset.opacity(0.6) : Theme.inset,
                    in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Horizontal row of equal-width pills.
struct PillRow<T: Hashable & Identifiable>: View {
    @Binding var selection: T
    let options: [T]
    let label: (T) -> String

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options) { option in
                Pill(label: label(option), selected: option == selection) {
                    selection = option
                }
            }
        }
    }
}

/// Vertical stack of full-width pills (Resolution / Frame rate columns).
struct PillColumn<T: Hashable & Identifiable>: View {
    @Binding var selection: T
    let options: [T]
    let label: (T) -> String

    var body: some View {
        VStack(spacing: 8) {
            ForEach(options) { option in
                Pill(label: label(option), selected: option == selection) {
                    selection = option
                }
            }
        }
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
    }
}

/// Quiet gray secondary button.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.textPrimary.opacity(configuration.isPressed ? 0.55 : 1))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Borderless blue text button ("+ Add videos").
struct LinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Theme.accent.opacity(configuration.isPressed ? 0.6 : 1))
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

/// Compact numeric field.
struct FieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Theme.inset, in: RoundedRectangle(cornerRadius: 6))
    }
}
