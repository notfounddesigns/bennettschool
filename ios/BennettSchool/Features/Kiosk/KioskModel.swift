import AudioToolbox
import SwiftUI

/// State machine for the timeclock kiosk: manager unlock → PIN pad → punch
/// actions → confirmation → back to the PIN pad.
@MainActor
final class KioskModel: ObservableObject {
    enum Step { case idle, loading, actions, success, failure }
    enum Punch { case clockIn, clockOut, startBreak, endBreak }

    struct Countdown: Equatable {
        let id = UUID()
        let duration: Double
    }

    private static let managerKey = "kiosk_manager"
    private static let claimedKey = "kiosk_claimed"
    private static let inactivitySeconds: Double = 7

    @Published private(set) var restoring = true
    @Published private(set) var manager: Student?
    @Published private(set) var pin = ""
    @Published private(set) var step: Step = .idle
    @Published private(set) var student: TimeclockStudent?
    @Published private(set) var session: ActiveSession?
    @Published private(set) var actionLoading = false
    @Published private(set) var message = ""
    @Published private(set) var countdown: Countdown?

    private let camera = PunchCamera()
    private var sceneActive = true
    private var cameraEnabled = true
    private var inactivityTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    /// Bumped on every reset so late network replies are ignored.
    private var generation = 0

    var locked: Bool { manager == nil }

    var status: ClockStatus {
        guard let session else { return .clockedOut }
        return session.activeBreak == nil ? .clockedIn : .onBreak
    }

    var statusLabel: String {
        switch status {
        case .clockedOut:
            return "Currently clocked out"
        case .onBreak:
            guard let start = session?.activeBreak?.breakStart else { return "On break" }
            return "On break since \(Format.time(start))"
        case .clockedIn:
            guard let start = session?.clockIn else { return "Clocked in" }
            return "Clocked in since \(Format.time(start))"
        }
    }

    // ── Manager gate ──────────────────────────────────────────────────────

    static func saveUnlockingManager(_ manager: Student) {
        Keychain.save(manager, for: managerKey)
        claimed = true
    }

    /// True once a manager has unlocked this device as a kiosk. From then on
    /// leaving kiosk mode takes a manager's password. Before that it does
    /// not, so someone who opened the kiosk by mistake can simply back out.
    private(set) static var claimed: Bool {
        get { UserDefaults.standard.bool(forKey: claimedKey) }
        set { UserDefaults.standard.set(newValue, forKey: claimedKey) }
    }

    /// Checks a name and password and returns the account if it is a manager's.
    func verifyManager(name: String, password: String) async throws -> Student {
        guard let parts = Format.splitName(name) else {
            throw APIError(message: "Please enter your first and last name.")
        }
        guard !password.isEmpty else {
            throw APIError(message: "Please enter your password.")
        }
        let signIn = try await API.login(first: parts.first, last: parts.last, password: password)
        // The sign-in was only a check; the kiosk keeps no session.
        API.endSession(signIn.token)
        switch signIn.outcome {
        case .firstTime:
            throw APIError(message: "Set up your password in the main app before using the kiosk.")
        case .ok(let student):
            guard student.isManager else {
                throw APIError(message: "Manager access is required.")
            }
            return student
        }
    }

    /// Re-unlocks after a relaunch if a manager previously unlocked this device.
    func restoreUnlock() async {
        defer { restoring = false }
        guard manager == nil, let saved = Keychain.load(Student.self, for: Self.managerKey) else { return }
        guard saved.isManager else {
            Keychain.delete(Self.managerKey)
            return
        }
        if let exists = try? await API.profileExists(saved.homebaseID), !exists {
            Keychain.delete(Self.managerKey)
            return
        }
        manager = saved
        // Covers kiosks that were set up before the exit password existed.
        Self.claimed = true
        updateCamera()
    }

    func unlock(name: String, password: String) async throws {
        let student = try await verifyManager(name: name, password: password)
        Self.saveUnlockingManager(student)
        API.audit(.login, actor: student, description: "\(student.name) unlocked the timeclock kiosk")
        manager = student
        updateCamera()
    }

    /// Locks the kiosk. `authorizer` is the manager whose password allowed it.
    func lock(by authorizer: Student) {
        API.audit(.logout, actor: authorizer, description: "\(authorizer.name) locked the timeclock kiosk")
        Keychain.delete(Self.managerKey)
        manager = nil
        reset()
        updateCamera()
    }

    /// Clears the kiosk's saved state when the device leaves kiosk mode.
    /// `authorizer` is nil only when no manager ever unlocked this device.
    func exitKiosk(by authorizer: Student?) {
        if let authorizer {
            API.audit(.logout, actor: authorizer, description: "\(authorizer.name) took this device out of kiosk mode")
        }
        Keychain.delete(Self.managerKey)
        Self.claimed = false
        manager = nil
        reset()
        updateCamera()
    }

    // ── Camera ────────────────────────────────────────────────────────────

    func setSceneActive(_ active: Bool) {
        sceneActive = active
        updateCamera()
    }

    private func updateCamera() {
        if cameraEnabled && sceneActive && !locked {
            Task { await camera.start() }
        } else {
            camera.stop()
        }
    }

    /// Takes and uploads the punch photo. Nil when there is no camera frame
    /// or the upload fails; the punch still goes ahead without one.
    private func capturePunchPhoto(for homebaseID: Int) async -> String? {
        guard let jpeg = await camera.captureJPEG() else { return nil }
        return await API.uploadPunchPhoto(homebaseID, jpeg: jpeg)
    }

    /// A sound and, on iPhone, a haptic, so the result registers without
    /// reading the screen. System sounds follow the device's mute setting.
    private func playFeedback(success: Bool) {
        UINotificationFeedbackGenerator().notificationOccurred(success ? .success : .error)
        AudioServicesPlaySystemSound(success ? 1057 : 1053)
    }

    #if DEBUG
    /// Drives the kiosk straight to one screen for CI screenshots, using the
    /// sample data in `PreviewData` and leaving the camera off.
    func applyPreview(_ screen: PreviewScreen) async {
        let kioskScreens: [PreviewScreen] = [.kioskPin, .kioskActions, .kioskSuccess, .kioskLockPrompt]
        guard kioskScreens.contains(screen) else { return }
        cameraEnabled = false
        manager = PreviewData.manager
        if screen == .kioskLockPrompt { return }
        if screen == .kioskPin {
            pin = "123"
            return
        }
        pin = "123456"
        await lookupPin()
        if screen == .kioskSuccess {
            await perform(.clockOut)
        }
        // Hold the screen still: stop the timers that would reset it.
        inactivityTask?.cancel()
        countdownTask?.cancel()
    }
    #endif

    // ── PIN pad ───────────────────────────────────────────────────────────

    func appendDigit(_ digit: Int) {
        guard step == .idle, pin.count < Config.pinLength else { return }
        pin += String(digit)
        if pin.count == Config.pinLength {
            Task { await lookupPin() }
        }
    }

    func deleteDigit() {
        guard step == .idle, !pin.isEmpty else { return }
        pin.removeLast()
    }

    private func lookupPin() async {
        step = .loading
        let token = generation
        do {
            guard let found = try await API.studentByPin(pin) else {
                guard token == generation else { return }
                showFailure("PIN not recognized. Please try again.")
                return
            }
            let open = try await API.activeSession(found.homebaseID)
            guard token == generation else { return }
            student = found
            session = open
            step = .actions
            startInactivityTimer()
        } catch {
            guard token == generation else { return }
            showFailure("Something went wrong. Please try again.")
        }
    }

    // ── Punches ───────────────────────────────────────────────────────────

    func perform(_ punch: Punch) async {
        guard step == .actions, !actionLoading, let student else { return }
        cancelTimers()
        actionLoading = true
        let token = generation
        let openSession = session

        do {
            let photo = await capturePunchPhoto(for: student.homebaseID)
            let success: String
            switch punch {
            case .clockIn:
                try await API.clockIn(student.homebaseID, photoPath: photo)
                success = "You have been clocked in!"
            case .clockOut:
                guard let openSession else { throw APIError(message: "No open session") }
                try await API.clockOut(entryID: openSession.id, photoPath: photo)
                success = "You have been clocked out. Have a great day!"
            case .startBreak:
                guard let openSession else { throw APIError(message: "No open session") }
                try await API.startBreak(entryID: openSession.id, photoPath: photo)
                success = "Your break has started."
            case .endBreak:
                guard let active = openSession?.activeBreak else { throw APIError(message: "No open break") }
                try await API.endBreak(breakID: active.id, photoPath: photo)
                success = "Welcome back, \(Format.titleCase(student.name))!"
            }
            guard token == generation else { return }
            actionLoading = false
            message = success
            step = .success
            playFeedback(success: true)
            startCountdown(3) { [weak self] in self?.reset() }
        } catch {
            guard token == generation else { return }
            actionLoading = false
            let failure: String
            switch punch {
            case .clockIn: failure = "Failed to clock in. Please try again."
            case .clockOut: failure = "Failed to clock out. Please try again."
            case .startBreak: failure = "Failed to start break. Please try again."
            case .endBreak: failure = "Failed to end break. Please try again."
            }
            showFailure(failure)
        }
    }

    // ── Transitions and timers ────────────────────────────────────────────

    func reset() {
        generation += 1
        cancelTimers()
        pin = ""
        step = .idle
        student = nil
        session = nil
        message = ""
        actionLoading = false
    }

    private func showFailure(_ text: String) {
        message = text
        step = .failure
        playFeedback(success: false)
        startCountdown(2.5) { [weak self] in self?.reset() }
    }

    /// After a pause on the actions screen, warn with a countdown, then reset
    /// so the next student never sees someone else's punch buttons.
    private func startInactivityTimer() {
        inactivityTask?.cancel()
        inactivityTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(KioskModel.inactivitySeconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.startCountdown(3) { [weak self] in self?.reset() }
        }
    }

    private func startCountdown(_ seconds: Double, then onComplete: @escaping @MainActor () -> Void) {
        countdownTask?.cancel()
        let current = Countdown(duration: seconds)
        countdown = current
        countdownTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self, self.countdown == current else { return }
            self.countdown = nil
            onComplete()
        }
    }

    private func cancelTimers() {
        inactivityTask?.cancel()
        inactivityTask = nil
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
    }
}
