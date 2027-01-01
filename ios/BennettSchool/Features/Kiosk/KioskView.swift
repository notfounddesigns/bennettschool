import SwiftUI

struct KioskView: View {
    @EnvironmentObject private var appSession: AppSession
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model = KioskModel()
    @State private var gate: Gate?

    /// What a manager's password is being asked for.
    private enum Gate: String, Identifiable {
        case lock, exit

        var id: String { rawValue }
        var title: String { self == .lock ? "Lock Kiosk" : "Exit Kiosk Mode" }
        var buttonTitle: String { self == .lock ? "Lock Kiosk" : "Exit Kiosk Mode" }
        var explanation: String {
            self == .lock
                ? "A manager must sign in to lock the timeclock."
                : "A manager must sign in to take this device out of kiosk mode."
        }
    }

    /// On iPad the kiosk is used at arm's length, so everything is larger.
    private var isLarge: Bool { sizeClass == .regular }

    /// The time the kiosk clock shows. In screenshot mode it is fixed at 9:41
    /// so it agrees with the status bar the screenshot script sets.
    private func clockDate(_ now: Date) -> Date {
        #if DEBUG
        if PreviewScreen.current != nil {
            return Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: now) ?? now
        }
        #endif
        return now
    }

    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 2) {
                    Text(Format.time(clockDate(context.date)))
                        .font(.system(size: isLarge ? 72 : 44, weight: .semibold, design: .serif))
                        .foregroundStyle(Theme.cream)
                        .monospacedDigit()
                    Text(Format.longDate(clockDate(context.date)))
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(.top, 24)

            Spacer(minLength: 16)

            // A ZStack, so the outgoing and incoming steps overlap while they
            // cross-fade instead of stacking.
            ZStack {
                if model.restoring {
                    ProgressView().tint(Theme.blush)
                } else if model.locked {
                    lockedCard
                        .transition(stepTransition)
                } else {
                    unlockedContent
                }
            }
            .frame(maxWidth: isLarge ? 560 : Theme.formWidth)
            .padding(.horizontal, 24)
            .dynamicTypeSize(isLarge ? max(typeSize, .xxxLarge) : typeSize)
            // Each step of a punch fades and settles into place.
            .animation(Motion.standard, value: model.step)
            .animation(Motion.standard, value: model.locked)
            .animation(Motion.standard, value: model.restoring)

            Spacer(minLength: 16)

            if !model.locked {
                Button {
                    gate = .lock
                } label: {
                    Label("Lock kiosk · \(Format.titleCase(model.manager?.name ?? ""))", systemImage: "lock")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .frame(minHeight: 44)
                }
                .padding(.bottom, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            await model.restoreUnlock()
            #if DEBUG
            if let screen = PreviewScreen.current {
                await model.applyPreview(screen)
                if screen == .kioskLockPrompt { gate = .lock }
            }
            #endif
        }
        .sheet(item: $gate) { gate in
            gateSheet(gate)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            model.setSceneActive(phase == .active)
        }
        .onChange(of: model.locked, initial: true) { _, locked in
            // An unlocked kiosk must not dim or sleep between students.
            UIApplication.shared.isIdleTimerDisabled = !locked
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // ── Locked ────────────────────────────────────────────────────────────

    private var lockedCard: some View {
        VStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 16) {
                Label("Kiosk locked", systemImage: "lock.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.cream)
                Text("A manager must sign in to unlock the timeclock.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)

                CredentialsForm(buttonTitle: "Unlock Kiosk") { name, password in
                    try await model.unlock(name: name, password: password)
                }
            }
            .card()

            Button("Exit kiosk mode") {
                // Free until a manager has set this device up as a kiosk.
                if KioskModel.claimed { gate = .exit } else { exitKiosk(by: nil) }
            }
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .frame(minHeight: 44)
        }
    }

    private func exitKiosk(by manager: Student?) {
        model.exitKiosk(by: manager)
        appSession.kioskMode = false
    }

    /// Asks for a manager's name and password before locking or leaving.
    private func gateSheet(_ gate: Gate) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(gate.explanation)
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)

                    CredentialsForm(buttonTitle: gate.buttonTitle) { name, password in
                        let manager = try await model.verifyManager(name: name, password: password)
                        await MainActor.run {
                            self.gate = nil
                            switch gate {
                            case .lock: model.lock(by: manager)
                            case .exit: exitKiosk(by: manager)
                            }
                        }
                    }
                }
                .frame(maxWidth: Theme.formWidth)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(gate.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { self.gate = nil }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.blush)
    }

    // ── Unlocked ──────────────────────────────────────────────────────────

    @ViewBuilder
    private var unlockedContent: some View {
        switch model.step {
        case .idle, .loading:
            PinPad(model: model, keySize: isLarge ? 112 : 76)
                .transition(stepTransition)
        case .actions:
            actionsCard
                .transition(stepTransition)
        case .success:
            resultCard(systemImage: "checkmark.circle.fill", color: Theme.sage)
                .transition(stepTransition)
        case .failure:
            resultCard(systemImage: "xmark.circle.fill", color: Theme.error)
                .transition(stepTransition)
        }
    }

    private var stepTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96))
    }

    private var actionsCard: some View {
        VStack(spacing: 18) {
            countdownBar

            AvatarView(name: model.student?.name ?? "", size: 72, color: statusColor)
            VStack(spacing: 4) {
                Text(Format.titleCase(model.student?.name ?? ""))
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.cream)
                Text(model.statusLabel)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }

            VStack(spacing: 12) {
                switch model.status {
                case .clockedOut:
                    punchButton("Clock In", .clockIn, color: Theme.sage)
                case .clockedIn:
                    punchButton("Start Break", .startBreak, color: Theme.blush)
                    punchButton("Clock Out", .clockOut, color: Theme.error)
                case .onBreak:
                    punchButton("End Break", .endBreak, color: Theme.sage)
                }

                Button("Cancel") { model.reset() }
                    .buttonStyle(SecondaryButtonStyle(minHeight: isLarge ? 64 : 50))
                    .disabled(model.actionLoading)
            }
        }
        .card()
    }

    private var statusColor: Color {
        switch model.status {
        case .clockedIn: return Theme.sage
        case .onBreak: return Theme.blush
        case .clockedOut: return Theme.muted
        }
    }

    private func punchButton(_ title: String, _ punch: KioskModel.Punch, color: Color) -> some View {
        Button {
            Task { await model.perform(punch) }
        } label: {
            LoadingLabel(title: title, loading: model.actionLoading)
        }
        .buttonStyle(PrimaryButtonStyle(color: color, minHeight: isLarge ? 96 : 60))
        .disabled(model.actionLoading)
    }

    private func resultCard(systemImage: String, color: Color) -> some View {
        VStack(spacing: 18) {
            ResultIcon(systemImage: systemImage, color: color)
            Text(model.message)
                .font(.title3.weight(.medium))
                .foregroundStyle(Theme.cream)
                .multilineTextAlignment(.center)
            countdownBar
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    @ViewBuilder
    private var countdownBar: some View {
        if let countdown = model.countdown {
            CountdownBar(duration: countdown.duration)
                .id(countdown.id)
        }
    }
}

// ── PIN pad ───────────────────────────────────────────────────────────────

private struct PinPad: View {
    @ObservedObject var model: KioskModel
    let keySize: CGFloat

    var body: some View {
        VStack(spacing: 28) {
            Text("Enter your PIN")
                .font(.title3.weight(.medium))
                .foregroundStyle(Theme.cream)

            HStack(spacing: 14) {
                ForEach(0..<Config.pinLength, id: \.self) { index in
                    Circle()
                        .fill(index < model.pin.count ? Theme.blush : Theme.surfaceRaised)
                        .frame(width: keySize * 0.21, height: keySize * 0.21)
                        .scaleEffect(index < model.pin.count ? 1.2 : 1)
                        .animation(Motion.quick, value: index < model.pin.count)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(model.pin.count) of \(Config.pinLength) digits entered")

            ZStack {
                if model.step == .loading {
                    ProgressView()
                        .tint(Theme.blush)
                        .frame(height: 4 * keySize + 3 * 16)
                } else {
                    Grid(horizontalSpacing: 20, verticalSpacing: 16) {
                        ForEach(0..<3, id: \.self) { row in
                            GridRow {
                                ForEach(1...3, id: \.self) { column in
                                    digitKey(row * 3 + column)
                                }
                            }
                        }
                        GridRow {
                            Color.clear.frame(width: keySize, height: keySize)
                            digitKey(0)
                            Button {
                                model.deleteDigit()
                            } label: {
                                Image(systemName: "delete.left")
                                    .font(.title2)
                                    .foregroundStyle(Theme.cream)
                                    .frame(width: keySize, height: keySize)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(PressScaleButtonStyle())
                            .accessibilityLabel("Delete")
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: model.pin)
    }

    private func digitKey(_ digit: Int) -> some View {
        Button {
            model.appendDigit(digit)
        } label: {
            Text("\(digit)")
                .font(.system(size: keySize * 0.4, weight: .medium))
                .foregroundStyle(Theme.cream)
                .frame(width: keySize, height: keySize)
        }
        .buttonStyle(KeyButtonStyle())
    }
}

/// A PIN key: lights up and dips the moment it is touched, so fast entry
/// always shows which key registered.
private struct KeyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.surfaceRaised : Theme.surface, in: Circle())
            .overlay { Circle().strokeBorder(Theme.border) }
            .contentShape(Circle())
            .pressScale(configuration.isPressed, to: 0.94)
    }
}

/// The tick or cross on a result card, popping in once.
private struct ResultIcon: View {
    let systemImage: String
    let color: Color
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 64))
            .foregroundStyle(color)
            .scaleEffect(shown || reduceMotion ? 1 : 0.5)
            .opacity(shown ? 1 : 0)
            .onAppear {
                withAnimation(.spring(duration: 0.45, bounce: 0.35)) { shown = true }
            }
            .accessibilityHidden(true)
    }
}

/// A bar that drains over `duration`, shown before the kiosk resets itself.
private struct CountdownBar: View {
    let duration: Double
    @State private var remaining: CGFloat = 1

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(Theme.blush)
                .frame(width: proxy.size.width * remaining)
        }
        .frame(height: 4)
        .frame(maxWidth: .infinity)
        .background(Theme.surfaceRaised, in: Capsule())
        .onAppear {
            withAnimation(.linear(duration: duration)) { remaining = 0 }
        }
        .accessibilityHidden(true)
    }
}
