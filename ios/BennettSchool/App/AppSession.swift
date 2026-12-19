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

    init() {
        kioskMode = UserDefaults.standard.bool(forKey: Self.kioskModeKey)
    }

    /// Restores the saved account on launch. The account is dropped only when
    /// the server confirms the profile is gone; being offline keeps it.
    func restore() async {
        guard phase == .restoring else { return }
        guard let saved = Keychain.load(Student.self, for: Self.employeeKey) else {
            phase = .signedOut
            return
        }
        if let exists = try? await API.profileExists(saved.homebaseID), !exists {
            Keychain.delete(Self.employeeKey)
            phase = .signedOut
        } else {
            phase = .signedIn(saved)
        }
    }

    func signIn(name: String, password: String) async throws {
        guard let parts = Format.splitName(name) else {
            throw APIError(message: "Please enter your first and last name.")
        }
        guard !password.isEmpty else {
            throw APIError(message: "Please enter your password.")
        }
        switch try await API.login(first: parts.first, last: parts.last, password: password) {
        case .ok(let student):
            API.audit(.login, actor: student, description: "\(student.name) signed in")
            complete(student)
        case .firstTime(let student):
            API.audit(.login, actor: student, description: "\(student.name) signed in")
            phase = .settingPassword(student)
        }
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
        Keychain.delete(Self.employeeKey)
        phase = .signedOut
        kioskMode = true
    }

    func signOut() {
        if case .signedIn(let student) = phase {
            API.audit(.logout, actor: student, description: "\(student.name) signed out")
        }
        Keychain.delete(Self.employeeKey)
        phase = .signedOut
    }
}
