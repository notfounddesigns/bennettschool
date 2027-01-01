import SwiftUI

/// Lets a student create or change the 6-digit PIN used at the kiosk.
struct ChangePinView: View {
    let student: Student
    let onSaved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var hasPin = true
    @State private var checking = true
    @State private var currentPin = ""
    @State private var newPin = ""
    @State private var confirmPin = ""
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if checking {
                        ProgressView()
                            .tint(Theme.blush)
                            .frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        Text(hasPin
                             ? "Enter your current PIN, then choose a new 6-digit PIN."
                             : "Choose a 6-digit PIN to clock in and out at the kiosk.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)

                        if hasPin {
                            pinField("Current PIN", text: $currentPin)
                        }
                        pinField("New PIN", text: $newPin)
                        pinField("Confirm new PIN", text: $confirmPin)

                        ErrorText(message: error)

                        Button(action: submit) {
                            LoadingLabel(title: hasPin ? "Update PIN" : "Create PIN", loading: loading)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(loading)
                    }
                }
                .animation(Motion.quick, value: error)
                .frame(maxWidth: Theme.formWidth)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(hasPin ? "Change PIN" : "Create PIN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .task {
            // If the check fails, assume a PIN exists; the server still
            // validates the current PIN.
            hasPin = (try? await API.studentHasPin(student.homebaseID)) ?? true
            checking = false
        }
    }

    private func pinField(_ title: String, text: Binding<String>) -> some View {
        SecureField(title, text: text)
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .fieldStyle()
            .onChange(of: text.wrappedValue) { _, value in
                let digits = String(value.filter(\.isNumber).prefix(Config.pinLength))
                if digits != value { text.wrappedValue = digits }
            }
    }

    private func isValidPin(_ pin: String) -> Bool {
        pin.count == Config.pinLength && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private func submit() {
        guard (!hasPin || isValidPin(currentPin)) && isValidPin(newPin) else {
            error = "PINs must be exactly 6 digits (numbers only)."
            return
        }
        guard newPin == confirmPin else {
            error = "New PIN and confirmation do not match."
            return
        }
        error = nil
        loading = true
        let changing = hasPin
        Task { @MainActor in
            do {
                if changing {
                    try await API.changePin(student.homebaseID, current: currentPin, new: newPin)
                } else {
                    try await API.setPin(student.homebaseID, pin: newPin)
                }
                API.audit(
                    .pinReset, actor: student,
                    description: "\(student.name) \(changing ? "changed" : "created") their timeclock PIN"
                )
                dismiss()
                onSaved(changing ? "Your PIN has been updated." : "Your PIN has been created.")
            } catch {
                self.error = error.localizedDescription
            }
            loading = false
        }
    }
}
