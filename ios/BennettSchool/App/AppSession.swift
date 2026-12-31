import SwiftUI

/// Who is signed in and which top-level screen is showing.
@MainActor
final class AppSession: ObservableObject {
    enum Phase: Equatable {
        case restoring
        case signedOut
        case settingPassword(Student)
        case signedIn(Student)
    }

    private static let employeeKey = "employee"
    private static let kioskModeKey = "kioskMode"

    @Published private(set) var phase: Phase = .restoring

    /// When true the device shows the timeclock kiosk instead of the portal,
    /// and keeps doing so across launches.
    @Published var kioskMode: Bool {
        didSet { UserDefaults.standard.set(kioskMode, forKey: Self.kioskModeKey) }
    }

    /// Set after a password sign-in on a device with biometrics, so the app
    /// can ask whether to use them next time. Held in memory only.
    @Published var biometricOffer: BiometricLogin.Credentials?

    init() {
        kioskMode = UserDefaults.standard.bool(forKey: Self.kioskModeKey)
    }

    /// Restores the saved account on launch. Who is signed in, and their
    /// role, comes from the server's answer for the saved session token. The
    /// account is dropped when the server says the session is over; being
    /// offline keeps it.
    func restore() async {
        guard phase == .restoring else { return }
        guard let saved = Keychain.load(Student.self, for: Self.employeeKey) else {
            phase = .signedOut
            return
        }
        do {
            if let student = try await API.sessionStudent() {
                complete(student)
            } else {
                forgetAccount()
                phase = .signedOut
            }
        } catch {
            phase = .signedIn(saved)
        }
    }

    private func forgetAccount() {
        Keychain.delete(Self.employeeKey)
        Keychain.sessionToken = nil
    }

    func signIn(name: String, password: String) async throws {
        guard let parts = Format.splitName(name) else {
            throw APIError(message: "Please enter your first and last name.")
        }
        guard !password.isEmpty else {
            throw APIError(message: "Please enter your password.")
        }
        let signIn = try await API.login(first: parts.first, last: parts.last, password: password)
        Keychain.sessionToken = signIn.token
        switch signIn.outcome {
        case .ok(let student):
            API.audit(.login, actor: student, description: "\(student.name) signed in")
            rememberForBiometrics(BiometricLogin.Credentials(name: name, password: password))
            complete(student)
        case .firstTime(let student):
            API.audit(.login, actor: student, description: "\(student.name) signed in")
            phase = .settingPassword(student)
        }
    }

    /// Signs in with the name and password saved behind Face ID or Touch ID.
    func signInWithBiometrics() async throws {
        let label = BiometricLogin.kind?.label ?? "biometrics"
        guard let saved = try await BiometricLogin.credentials(reason: "Sign in to Bennett School with \(label)") else {
            return
        }
        try await signIn(name: saved.name, password: saved.password)
    }

    /// Keeps a saved sign-in current, or queues the offer to create one.
    private func rememberForBiometrics(_ credentials: BiometricLogin.Credentials) {
        guard BiometricLogin.kind != nil else { return }
        if BiometricLogin.isEnabled(for: credentials.name) {
            try? BiometricLogin.enable(credentials)
        } else {
            biometricOffer = credentials
        }
    }

    func acceptBiometricOffer() {
        guard let offer = biometricOffer else { return }
        biometricOffer = nil
        try? BiometricLogin.enable(offer)
    }

    func setPassword(_ password: String, for student: Student) async throws {
        try await API.setPassword(for: student, password: password)
    }

    /// Persists the account and moves to the signed-in screens.
    func complete(_ student: Student) {
        Keychain.save(student, for: Self.employeeKey)
        phase = .signedIn(student)
    }

    /// Hands the device over to the kiosk, already unlocked by this manager.
    /// The portal session ends so leaving the kiosk never reveals an account.
    func startKiosk(unlockedBy manager: Student) {
        KioskModel.saveUnlockingManager(manager)
        API.endSession(Keychain.sessionToken)
        forgetAccount()
        biometricOffer = nil
        phase = .signedOut
        kioskMode = true
    }

    func signOut() {
        if case .signedIn(let student) = phase {
            API.audit(.logout, actor: student, description: "\(student.name) signed out")
        }
        API.endSession(Keychain.sessionToken)
        forgetAccount()
        biometricOffer = nil
        phase = .signedOut
    }
}
