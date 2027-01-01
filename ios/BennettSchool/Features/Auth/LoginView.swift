import SwiftUI

/// Name + password form shared by portal sign-in and the kiosk unlock screen.
struct CredentialsForm: View {
    let buttonTitle: String
    let submit: (_ name: String, _ password: String) async throws -> Void

    @State private var name = ""
    @State private var password = ""
    @State private var error: String?
    @State private var loading = false
    @State private var rejections = 0
    @FocusState private var focus: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field { case name, password }

    var body: some View {
        VStack(spacing: 14) {
            TextField("First and last name", text: $name)
                .textContentType(.name)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .name)
                .onSubmit { focus = .password }
                .fieldStyle()

            SecureField("Password", text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .focused($focus, equals: .password)
                .onSubmit { run() }
                .fieldStyle()

            ErrorText(message: error)

            Button(action: run) {
                LoadingLabel(title: buttonTitle, loading: loading)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(loading)
        }
        .animation(Motion.quick, value: error)
        // A rejected sign-in shakes the form once.
        .modifier(Shake(animatableData: reduceMotion ? 0 : CGFloat(rejections)))
        .animation(.linear(duration: 0.4), value: rejections)
        .sensoryFeedback(.error, trigger: rejections)
    }

    private func run() {
        guard !loading else { return }
        error = nil
        loading = true
        let enteredName = name
        let enteredPassword = password
        Task { @MainActor in
            do {
                try await submit(enteredName, enteredPassword)
            } catch {
                self.error = error.localizedDescription
                rejections += 1
            }
            password = ""
            loading = false
        }
    }
}

struct LoginView: View {
    @EnvironmentObject private var session: AppSession
    @State private var biometric = BiometricLogin.offeredKind
    @State private var biometricError: String?
    @State private var biometricLoading = false

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 260)
                    .accessibilityLabel("Bennett Cosmetology School")
                    .appear(0)

                VStack(alignment: .leading, spacing: 18) {
                    Text("Student Portal")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.cream)

                    CredentialsForm(buttonTitle: "Sign In") { name, password in
                        try await session.signIn(name: name, password: password)
                    }

                    if let biometric {
                        Button(action: signInWithBiometrics) {
                            if biometricLoading {
                                ProgressView().tint(Theme.cream)
                            } else {
                                Label("Sign In with \(biometric.label)", systemImage: biometric.systemImage)
                            }
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(biometricLoading)

                        if let name = BiometricLogin.savedName {
                            Text("Signs in as \(Format.titleCase(name)).")
                                .font(.footnote)
                                .foregroundStyle(Theme.muted)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }
                    ErrorText(message: biometricError)
                }
                .animation(Motion.quick, value: biometricError)
                .card()
                .appear(1)

                Button("Use this device as the timeclock kiosk") {
                    session.kioskMode = true
                }
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .appear(2)
            }
            .frame(maxWidth: Theme.formWidth)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func signInWithBiometrics() {
        guard !biometricLoading else { return }
        biometricError = nil
        biometricLoading = true
        Task { @MainActor in
            do {
                try await session.signInWithBiometrics()
            } catch {
                biometricError = error.localizedDescription
            }
            // The saved sign-in may have just been invalidated.
            biometric = BiometricLogin.offeredKind
            biometricLoading = false
        }
    }
}
