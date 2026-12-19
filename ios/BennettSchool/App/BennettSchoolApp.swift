import SwiftUI

@main
struct BennettSchoolApp: App {
    @StateObject private var session = AppSession()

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
            .environmentObject(session)
            .preferredColorScheme(.dark)
            .tint(Theme.blush)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var session: AppSession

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
        .task { await session.restore() }
    }
}
