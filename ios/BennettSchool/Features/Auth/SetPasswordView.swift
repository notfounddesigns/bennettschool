import SwiftUI

/// Required on first sign-in, before the account has a password.
struct SetPasswordView: View {
    let student: Student
    @EnvironmentObject private var session: AppSession

    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Create your password")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.cream)
                Text("Welcome, \(Format.titleCase(student.name)). Choose a password of at least 8 characters.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)

                SecureField("New password", text: $newPassword)
                    .textContentType(.newPassword)
                    .fieldStyle()
                SecureField("Confirm password", text: $confirmPassword)
                    .textContentType(.newPassword)
                    .fieldStyle()

                ErrorText(message: error)

                Button(action: submit) {
                    LoadingLabel(title: "Save Password", loading: loading)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(loading)

                Button("Back to sign in") { session.signOut() }
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
            }
            .animation(Motion.quick, value: error)
            .card()
            .appear()
            .frame(maxWidth: Theme.formWidth)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }

    private func submit() {
        error = nil
        guard newPassword.count >= 8 else {
            error = "Password must be at least 8 characters."
            return
        }
        guard newPassword == confirmPassword else {
            error = "Passwords do not match."
            return
        }
        loading = true
        let password = newPassword
        Task { @MainActor in
            do {
                try await session.setPassword(password, for: student)
                session.complete(student)
            } catch {
                self.error = error.localizedDescription
                newPassword = ""
                confirmPassword = ""
            }
            loading = false
        }
    }
}
