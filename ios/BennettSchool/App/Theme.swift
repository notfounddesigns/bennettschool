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

/// Shared animation curves. All of them are short, and views only animate
/// opacity, scale, offset and trim, so nothing outlasts the tap that caused
/// it or costs a layout pass per frame.
enum Motion {
    /// Press feedback, selection and small state changes.
    static let quick = Animation.snappy(duration: 0.2)
    /// Content appearing, leaving or moving.
    static let standard = Animation.smooth(duration: 0.3)
    /// The few moments worth a little bounce: a toast, a result, a ring filling.
    static let emphasized = Animation.spring(duration: 0.45, bounce: 0.22)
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
            .pressScale(configuration.isPressed)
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
            .pressScale(configuration.isPressed)
    }
}

/// Shrinks its label slightly while pressed. For tiles and other custom
/// buttons that have no fill to dim.
struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.pressScale(configuration.isPressed, to: 0.96)
    }
}

/// A button label that swaps to a spinner while work is in flight.
struct LoadingLabel: View {
    let title: String
    let loading: Bool

    var body: some View {
        // A ZStack, so the two overlap if the swap is ever animated.
        ZStack {
            if loading {
                ProgressView().tint(.white)
            } else {
                Text(title)
            }
        }
    }
}

struct FieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.inputRadius))
            .overlay { RoundedRectangle(cornerRadius: Theme.inputRadius).strokeBorder(Theme.border) }
            .foregroundStyle(Theme.cream)
    }
}

/// Fades and lifts a view into place the first time it appears. `index`
/// staggers neighbours so a screen settles top to bottom.
private struct AppearModifier: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 12)
            .onAppear {
                guard !shown else { return }
                withAnimation(Motion.standard.delay(Double(index) * 0.05)) { shown = true }
            }
    }
}

/// A brief side-to-side shake for a rejected form. Advance `animatableData`
/// by one to play it once.
struct Shake: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 7 * sin(animatableData * .pi * 3), y: 0))
    }
}

extension View {
    func fieldStyle() -> some View { modifier(FieldStyle()) }

    func appear(_ index: Int = 0) -> some View { modifier(AppearModifier(index: index)) }

    /// Press feedback for button styles: the press lands at once and the
    /// release springs back.
    func pressScale(_ pressed: Bool, to scale: CGFloat = 0.97) -> some View {
        scaleEffect(pressed ? scale : 1)
            .animation(pressed ? nil : Motion.quick, value: pressed)
    }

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
            .overlay { RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.border) }
    }
}

/// An inline error under a form. Animate the form on the message to have it
/// fade in and push the button down rather than jump.
struct ErrorText: View {
    let message: String?

    var body: some View {
        if let message, !message.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .accessibilityHidden(true)
                Text(message)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(Theme.error)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.error.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.inputRadius))
            .transition(.opacity)
        }
    }
}

/// A small capsule for a figure or a status, with an optional icon.
struct Chip: View {
    let text: String
    var systemImage: String? = nil
    var color: Color = Theme.cream

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            Text(text)
                .monospacedDigit()
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(color)
        .lineLimit(1)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(color.opacity(0.15), in: Capsule())
    }
}

/// What a list or a pane shows when it has nothing in it.
struct EmptyState: View {
    var systemImage: String = "tray"
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.muted.opacity(0.7))
                .accessibilityHidden(true)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(32)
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
            .animation(Motion.standard, value: color)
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
                Chip(text: detail)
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

    private var clamped: Double { min(max(fraction, 0), 1) }

    var body: some View {
        ZStack {
            Circle().stroke(Theme.surfaceRaised, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(Theme.blush, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // Sweeps round from empty when the figure first loads.
                .animation(.smooth(duration: 0.7), value: clamped)
            Text(label)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.cream)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(Motion.standard, value: label)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) of the way to graduation")
    }
}
