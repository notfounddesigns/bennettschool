import SwiftUI

/// Managers land here until the management dashboard is built natively.
struct ManagerHomeView: View {
    let manager: Student
    @EnvironmentObject private var session: AppSession

    var body: some View {
        VStack(spacing: 24) {
            AvatarView(name: manager.name, size: 72)
            Text(Format.titleCase(manager.name))
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.cream)

            VStack(alignment: .leading, spacing: 16) {
                Text("Management tools are on the web portal for now. From this app you can set this device up as the timeclock kiosk.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)

                Button("Start Timeclock Kiosk") {
                    session.startKiosk(unlockedBy: manager)
                }
                .buttonStyle(PrimaryButtonStyle())

                Button("Sign Out") { session.signOut() }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .card()
        }
        .frame(maxWidth: Theme.formWidth)
        .padding(24)
    }
}
