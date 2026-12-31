import SwiftUI

/// Brand colours and shared controls, matching the tokens in `src/style.css`.
enum Theme {
    static let background = Color(hex: 0x292728)
    static let surface = Color(hex: 0x3B3A3A)
    static let surfaceRaised = Color(hex: 0x4A4848)
    static let cream = Color(hex: 0xF9F5EF)
    static let blush = Color(hex: 0xD4896A)
    static let sage = Color(hex: 0x7A9E8E)
    static let error = Color(hex: 0xE0685A)
    static let warning = Color(hex: 0xD9A441)
    static let muted = Color(hex: 0x8A8A8E)
    static let border = Color.white.opacity(0.08)

    static let cardRadius: CGFloat = 14
    static let inputRadius: CGFloat = 8

    /// Forms and cards stay readable on iPad by not stretching edge to edge.
    static let formWidth: CGFloat = 420
    static let contentWidth: CGFloat = 640
    /// Two-column layouts on iPad.
    static let wideContentWidth: CGFloat = 960
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = Theme.blush
    var minHeight: CGFloat = 50
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .background(color.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: Theme.inputRadius))
            .opacity(isEnabled ? 1 : 0.5)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var minHeight: CGFloat = 50

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.cream)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .background(Theme.surfaceRaised.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: Theme.inputRadius))
    }
}

/// A button label that swaps to a spinner while work is in flight.
struct LoadingLabel: View {
    let title: String
    let loading: Bool

    var body: some View {
        if loading {
            ProgressView().tint(.white)
        } else {
            Text(title)
        }
    }
}

struct FieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.inputRadius))
            .foregroundStyle(Theme.cream)
    }
}

extension View {
    func fieldStyle() -> some View { modifier(FieldStyle()) }

    /// Paints a navigation column in the brand background instead of the
    /// system's, which is black in dark mode.
    @ViewBuilder
    func navigationBackground() -> some View {
        if #available(iOS 18.0, *) {
            containerBackground(Theme.background, for: .navigation)
        } else {
            self
        }
    }

    func card() -> some View {
        self
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }
}

struct ErrorText: View {
    let message: String?

    var body: some View {
        if let message, !message.isEmpty {
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.error)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct AvatarView: View {
    let name: String
    var size: CGFloat = 48
    var color: Color = Theme.blush

    var body: some View {
        Text(Format.initials(name))
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .accessibilityHidden(true)
    }
}

/// A list section title with an optional figure on the right, such as a
/// month and its total hours.
struct SectionHeader: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            if let detail {
                Text(detail).monospacedDigit()
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.muted)
        .textCase(nil)
    }
}

/// A circular progress indicator with a label in the middle.
struct ProgressRing: View {
    let fraction: Double
    let label: String
    var size: CGFloat = 92
    var lineWidth: CGFloat = 9

    var body: some View {
        ZStack {
            Circle().stroke(Theme.surfaceRaised, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(Theme.blush, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(label)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.cream)
                .monospacedDigit()
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) of the way to graduation")
    }
}
