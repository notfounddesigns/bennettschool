import SwiftUI

@main
struct BennettSchoolApp: App {
    @StateObject private var session = AppSession()
    @StateObject private var toasts = ToastCenter()

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if let screen = PreviewScreen.current {
                    PreviewRoot(screen: screen)
                } else {
                    RootView()
                }
                #else
                RootView()
                #endif
            }
            .modifier(ToastHost())
            .environmentObject(session)
            .environmentObject(toasts)
            .preferredColorScheme(.dark)
            .tint(Theme.blush)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var session: AppSession

    /// Which top-level screen is showing, for animating between them.
    private var stage: Int {
        if session.kioskMode { return 0 }
        switch session.phase {
        case .restoring: return 1
        case .signedOut: return 2
        case .settingPassword: return 3
        case .signedIn: return 4
        }
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            if session.kioskMode {
                KioskView()
            } else {
                switch session.phase {
                case .restoring:
                    ProgressView().tint(Theme.blush)
                case .signedOut:
                    LoginView()
                case .settingPassword(let student):
                    SetPasswordView(student: student)
                case .signedIn(let student):
                    if student.isManager {
                        ManagerDashboardView(manager: student)
                    } else {
                        StudentDashboardView(student: student)
                    }
                }
            }
        }
        // Signing in or out, and entering or leaving the kiosk, cross-fade.
        .animation(Motion.standard, value: stage)
        .task { await session.restore() }
        .alert(
            "Sign in with \(BiometricLogin.kind?.label ?? "biometrics") next time?",
            isPresented: Binding(
                get: { session.biometricOffer != nil && !session.kioskMode },
                set: { if !$0 { session.biometricOffer = nil } }
            )
        ) {
            Button("Turn On") { session.acceptBiometricOffer() }
            Button("Not Now", role: .cancel) { session.biometricOffer = nil }
        } message: {
            Text("Your sign-in is saved on this device only and unlocked with your face or fingerprint.")
        }
    }
}
