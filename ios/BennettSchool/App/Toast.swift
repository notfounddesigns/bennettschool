import SwiftUI

/// A short message that rises from the bottom of the screen and clears
/// itself. Used for the result of something the person just did; errors that
/// belong to a form stay inline in the form.
struct Toast: Equatable, Identifiable {
    enum Kind { case success, error, info }

    let id = UUID()
    let kind: Kind
    let message: String

    static func success(_ message: String) -> Toast { Toast(kind: .success, message: message) }
    static func error(_ message: String) -> Toast { Toast(kind: .error, message: message) }
    static func info(_ message: String) -> Toast { Toast(kind: .info, message: message) }

    /// Long enough to read: about three seconds, more for a longer message
    /// or an error.
    var duration: Double {
        let reading = min(max(Double(message.count) / 18, 3), 6)
        return kind == .error ? reading + 1.5 : reading
    }
}

/// Holds the toast on screen. One at a time; a new one replaces the last.
@MainActor
final class ToastCenter: ObservableObject {
    @Published private(set) var current: Toast?
    private var dismissal: Task<Void, Never>?

    func show(_ toast: Toast) {
        dismissal?.cancel()
        withAnimation(Motion.emphasized) { current = toast }
        AccessibilityNotification.Announcement(toast.message).post()
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .seconds(toast.duration))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissal?.cancel()
        withAnimation(Motion.standard) { current = nil }
    }
}

/// Draws the current toast over the app, above the tab bar when a manager
/// is signed in.
struct ToastHost: ViewModifier {
    @EnvironmentObject private var toasts: ToastCenter
    @EnvironmentObject private var session: AppSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bottomInset: CGFloat {
        if case .signedIn(let student) = session.phase, student.isManager, !session.kioskMode {
            return 60
        }
        return 8
    }

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            ZStack {
                if let toast = toasts.current {
                    ToastView(toast: toast) { toasts.dismiss() }
                        .id(toast.id)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(maxWidth: 480)
            .padding(.horizontal, 16)
            .padding(.bottom, bottomInset)
            .sensoryFeedback(trigger: toasts.current) { _, toast in
                guard let toast else { return nil }
                switch toast.kind {
                case .success: return .success
                case .error: return .error
                case .info: return .selection
                }
            }
        }
    }
}

private struct ToastView: View {
    let toast: Toast
    let dismiss: () -> Void

    private var systemImage: String {
        switch toast.kind {
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private var color: Color {
        switch toast.kind {
        case .success: return Theme.sage
        case .error: return Theme.error
        case .info: return Theme.blush
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(toast.message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.cream)
                .multilineTextAlignment(.leading)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.surfaceRaised, in: shape)
        .overlay { shape.strokeBorder(color.opacity(0.4)) }
        .compositingGroup()
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
        .contentShape(shape)
        .onTapGesture(perform: dismiss)
        .gesture(
            DragGesture(minimumDistance: 8).onEnded { drag in
                if drag.translation.height > 8 { dismiss() }
            }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Dismisses this message")
    }
}
