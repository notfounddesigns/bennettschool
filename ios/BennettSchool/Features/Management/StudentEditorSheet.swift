import SwiftUI

/// Adds a student to the roster, or changes an existing student's name and role.
struct StudentEditorSheet: View {
    enum Mode {
        case add
        case edit(Student)
    }

    let manager: Student
    let mode: Mode
    /// Called after a successful save, once the sheet has closed, with the
    /// saved student and a message to show.
    let onSaved: (Student, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var fullName: String
    @State private var roleID: Int
    @State private var roles: [Role] = []
    @State private var rolesFailed = false
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field { case first, last, full }

    init(manager: Student, mode: Mode, onSaved: @escaping (Student, String) -> Void) {
        self.manager = manager
        self.mode = mode
        self.onSaved = onSaved
        switch mode {
        case .add:
            _fullName = State(initialValue: "")
            _roleID = State(initialValue: 1)
        case .edit(let student):
            _fullName = State(initialValue: Format.titleCase(student.name))
            _roleID = State(initialValue: student.roleID)
        }
    }

    private var editing: Student? {
        if case .edit(let student) = mode { return student }
        return nil
    }

    /// Changing your own role could lock you out of the management dashboard.
    private var isOwnProfile: Bool { editing?.homebaseID == manager.homebaseID }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if editing == nil {
                        nameField("First Name", text: $firstName, field: .first, next: .last)
                        nameField("Last Name", text: $lastName, field: .last, next: nil)
                    } else {
                        nameField("Full Name", text: $fullName, field: .full, next: nil)
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    if roles.isEmpty {
                        LabeledContent("Role") {
                            if rolesFailed {
                                Text("Could not load roles")
                            } else {
                                ProgressView()
                            }
                        }
                    } else {
                        Picker("Role", selection: $roleID) {
                            ForEach(roles) { Text($0.name).tag($0.id) }
                        }
                        .disabled(isOwnProfile)
                    }
                } footer: {
                    if isOwnProfile {
                        Text("You cannot change your own role.")
                    } else if editing == nil {
                        Text("They sign in with the password \(API.defaultStudentPassword) and choose their own afterwards.")
                    }
                }
                .listRowBackground(Theme.surface)

                if let error {
                    Section {
                        ErrorText(message: error)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editing == nil ? "Add Student" : "Edit Student")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button(editing == nil ? "Add" : "Save", action: save)
                    }
                }
            }
            .interactiveDismissDisabled(saving)
            .task { await loadRoles() }
            .onAppear {
                #if DEBUG
                // Screenshots are taken without the keyboard covering the form.
                if PreviewScreen.current != nil { return }
                #endif
                if editing == nil { focus = .first }
            }
        }
    }

    private func nameField(_ label: String, text: Binding<String>, field: Field, next: Field?) -> some View {
        LabeledContent(label) {
            TextField(label, text: text)
                .multilineTextAlignment(.trailing)
                .textContentType(.name)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focus, equals: field)
                .submitLabel(next == nil ? .done : .next)
                .onSubmit { focus = next }
        }
    }

    private func loadRoles() async {
        do {
            roles = try await API.fetchRoles()
            // Keep the picker valid if the current role is not in the list.
            if !roles.isEmpty, !roles.contains(where: { $0.id == roleID }), editing == nil {
                roleID = roles[0].id
            }
        } catch {
            rolesFailed = true
        }
    }

    /// Names are stored in lower case with single spaces, as on the web.
    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    private func save() {
        let name: String
        if editing == nil {
            let first = Self.normalized(firstName)
            let last = Self.normalized(lastName)
            guard !first.isEmpty, !last.isEmpty else {
                error = first.isEmpty && last.isEmpty
                    ? "First and last name are required."
                    : first.isEmpty ? "First name is required." : "Last name is required."
                return
            }
            name = "\(first) \(last)"
        } else {
            name = Self.normalized(fullName)
            guard !name.isEmpty else {
                error = "Name is required."
                return
            }
        }

        error = nil
        saving = true
        focus = nil
        Task { @MainActor in
            defer { saving = false }
            do {
                let saved: Student
                let message: String
                if let editing {
                    try await API.updateStudentName(editing.homebaseID, name: name)
                    if !isOwnProfile {
                        try await API.updateStudentRole(editing.homebaseID, roleID: roleID)
                    }
                    let roleName = roles.first { $0.id == roleID }?.name ?? String(roleID)
                    API.audit(
                        .roleChange, actor: manager, targetID: editing.homebaseID, targetName: name,
                        description: "Updated profile for \(Format.titleCase(name)) (role: \(roleName))"
                    )
                    saved = Student(homebaseID: editing.homebaseID, name: name, roleID: roleID)
                    message = "Student updated."
                } else {
                    saved = try await API.addStudent(name: name, roleID: roleID)
                    message = "\(Format.titleCase(name)) added. Default password: \(API.defaultStudentPassword)"
                }
                dismiss()
                onSaved(saved, message)
            } catch {
                self.error = editing == nil
                    ? "Could not add student. Please try again."
                    : "Could not update student. Please try again."
            }
        }
    }
}
