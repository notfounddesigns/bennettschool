import SwiftUI

/// The kinds of record a manager can add for a student.
enum EntryKind: String, CaseIterable, Identifiable {
    case shift = "Timepunch Hours"
    case de = "DE Hours"
    case exam = "Exam Grade"
    case ws = "WS Grade"

    var id: String { rawValue }
    var isGrade: Bool { self == .exam || self == .ws }
}

/// What the entry editor was opened for.
struct EntryEditorTarget: Identifiable {
    enum Mode {
        case add(EntryKind)
        case shift(TimeclockStatusEntry)
        case de(DeEntry)
        case grade(GradeEntry)
    }

    let id = UUID()
    let mode: Mode
}

/// Removing a record hides it everywhere but keeps the row, as on the web.
enum RecordRemoval {
    static func remove(_ entry: DeEntry, student: Student, by manager: Student) async throws {
        try await API.removeDeHours(id: entry.id)
        API.audit(
            .deHoursRemove, actor: manager, targetID: student.homebaseID, targetName: student.name,
            description: "Deleted a DE hours entry (\(Format.plainNumber(entry.hours)) hrs, \(entry.date))"
        )
    }

    static func remove(_ grade: GradeEntry, student: Student, by manager: Student) async throws {
        try await API.removeGrade(id: grade.id)
        API.audit(
            .gradeRemove, actor: manager, targetID: student.homebaseID, targetName: student.name,
            description: "Deleted \(gradeLabel(isWS: grade.isWS)) entry (\(grade.project ?? "") / \(grade.category ?? ""), \(grade.date))"
        )
    }

    static func gradeLabel(isWS: Bool) -> String {
        isWS ? "a WS grade" : "an exam grade"
    }
}

/// Adds or edits one shift, DE hours entry or grade for a student.
struct EntryEditorSheet: View {
    let student: Student
    let manager: Student
    let mode: EntryEditorTarget.Mode
    /// Called after a successful save or delete, once the sheet has closed.
    let onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var kind: EntryKind
    @State private var punch: PunchDraft
    @State private var hours = ""
    @State private var module = ""
    @State private var percentage = ""
    @State private var verified = true
    @State private var score = ""
    @State private var project = ""
    @State private var category = ""
    @State private var notes = ""

    @State private var shiftDetail: ShiftDetail?
    @State private var hadBreak = false
    @State private var loadingDetail = false
    @State private var saving = false
    @State private var error: String?
    @State private var confirmingDelete = false

    init(student: Student, manager: Student, mode: EntryEditorTarget.Mode, onChanged: @escaping () -> Void) {
        self.student = student
        self.manager = manager
        self.mode = mode
        self.onChanged = onChanged

        var kind = EntryKind.shift
        var punch = PunchDraft()
        switch mode {
        case .add(let requested):
            kind = requested
        case .shift(let entry):
            kind = .shift
            punch = Self.draft(day: entry.date, clockIn: entry.clockIn, clockOut: entry.clockOut,
                               breakStart: entry.breakStart, breakEnd: entry.breakEnd)
            _hadBreak = State(initialValue: entry.breakStart != nil)
        case .de(let entry):
            kind = .de
            punch.day = Format.day(entry.date) ?? punch.day
            _hours = State(initialValue: EntryInput.text(entry.hours))
            _module = State(initialValue: entry.module ?? "")
            _percentage = State(initialValue: EntryInput.text(entry.percentage))
            _verified = State(initialValue: entry.verified)
        case .grade(let grade):
            kind = grade.isWS ? .ws : .exam
            punch.day = Format.day(grade.date) ?? punch.day
            _score = State(initialValue: EntryInput.text(grade.score))
            _project = State(initialValue: grade.project ?? "")
            _category = State(initialValue: grade.category ?? "")
            _notes = State(initialValue: grade.notes ?? "")
        }
        _kind = State(initialValue: kind)
        _punch = State(initialValue: punch)
    }

    private var isEditing: Bool {
        if case .add = mode { return false }
        return true
    }

    private var title: String {
        switch mode {
        case .add: return "Add Entry"
        case .shift: return "Edit Timepunch"
        case .de: return "Edit DE Hours"
        case .grade(let grade): return grade.isWS ? "Edit WS Grade" : "Edit Exam Grade"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Student", value: Format.titleCase(student.name))
                    if !isEditing {
                        Picker("Type", selection: $kind) {
                            ForEach(EntryKind.allCases) { Text($0.rawValue).tag($0) }
                        }
                    }
                    if isEditing {
                        LabeledContent("Date", value: Format.simpleDate(Roster.localDay(punch.day)))
                    } else {
                        DatePicker("Date", selection: $punch.day, in: ...Date(), displayedComponents: .date)
                    }
                }
                .listRowBackground(Theme.surface)

                Group {
                    switch kind {
                    case .shift: shiftFields
                    case .de: deFields
                    case .exam, .ws: gradeFields
                    }
                }
                .listRowBackground(Theme.surface)

                if let error {
                    Section {
                        ErrorText(message: error)
                    }
                    .listRowBackground(Color.clear)
                }

                if canDelete {
                    Section {
                        Button("Delete Entry", role: .destructive) { confirmingDelete = true }
                            .frame(maxWidth: .infinity)
                            .disabled(saving)
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Save", action: save)
                            .disabled(loadingDetail)
                    }
                }
            }
            .confirmationDialog("Delete this entry?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete Entry", role: .destructive, action: delete)
            } message: {
                Text("It will no longer count toward the student's records.")
            }
            .interactiveDismissDisabled(saving)
            .task { await loadShiftDetail() }
        }
    }

    // ── Fields ────────────────────────────────────────────────────────────

    @ViewBuilder
    private var shiftFields: some View {
        Section {
            DatePicker("Clock In", selection: $punch.clockIn, displayedComponents: .hourAndMinute)
            DatePicker("Clock Out", selection: $punch.clockOut, displayedComponents: .hourAndMinute)
        }
        Section {
            Toggle("Break", isOn: $punch.hasBreak)
                .tint(Theme.blush)
                // A recorded break can be changed but not removed.
                .disabled(hadBreak)
            if punch.hasBreak {
                DatePicker("Break Start", selection: $punch.breakStart, displayedComponents: .hourAndMinute)
                DatePicker("Break End", selection: $punch.breakEnd, displayedComponents: .hourAndMinute)
            }
        }
        Section {
            LabeledContent("Hours Worked") {
                Text(punch.workedHours.map { Format.hours($0) } ?? "—")
                    .monospacedDigit()
            }
        } footer: {
            if loadingDetail {
                Text("Loading this entry…")
            }
        }
    }

    @ViewBuilder
    private var deFields: some View {
        Section {
            numberField("Hours", text: $hours, placeholder: "0")
            textField("Module", text: $module, placeholder: "Module name")
            numberField("Percentage", text: $percentage, placeholder: "Optional")
            if isEditing {
                Toggle("Verified", isOn: $verified)
                    .tint(Theme.blush)
            }
        }
    }

    @ViewBuilder
    private var gradeFields: some View {
        Section {
            numberField(kind == .ws ? "Percentage" : "Score", text: $score, placeholder: "100")
            textField("Project", text: $project, placeholder: "Project")
            textField("Category", text: $category, placeholder: "Category")
            if !isEditing {
                textField("Notes", text: $notes, placeholder: "Optional")
            }
        }
    }

    private func numberField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        LabeledContent(label) {
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
    }

    private func textField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        LabeledContent(label) {
            TextField(placeholder, text: text)
                .multilineTextAlignment(.trailing)
        }
    }

    private var canDelete: Bool {
        switch mode {
        case .de, .grade: return true
        case .add, .shift: return false
        }
    }

    // ── Loading ───────────────────────────────────────────────────────────

    private static func draft(day: String, clockIn: String?, clockOut: String?, breakStart: String?, breakEnd: String?) -> PunchDraft {
        var draft = PunchDraft(day: Format.day(day) ?? Date())
        if let start = Format.timestamp(clockIn) { draft.clockIn = start }
        if let end = Format.timestamp(clockOut) { draft.clockOut = end }
        if let pauseStart = Format.timestamp(breakStart) {
            draft.hasBreak = true
            draft.breakStart = pauseStart
            draft.breakEnd = Format.timestamp(breakEnd) ?? pauseStart.addingTimeInterval(30 * 60)
        }
        return draft
    }

    /// A shift row only knows the student and clock-in time; the ids needed
    /// to save changes come from the entry itself.
    private func loadShiftDetail() async {
        guard case .shift(let entry) = mode, shiftDetail == nil else { return }
        loadingDetail = true
        defer { loadingDetail = false }
        guard let detail = try? await API.fetchShiftDetail(homebaseID: entry.homebaseID, clockIn: entry.clockIn) else {
            error = "Could not load this entry."
            return
        }
        shiftDetail = detail
        let first = detail.breaks.first
        punch = Self.draft(day: entry.date, clockIn: detail.clockIn, clockOut: detail.clockOut,
                           breakStart: first?.start, breakEnd: first?.end)
        hadBreak = first != nil
    }

    // ── Saving ────────────────────────────────────────────────────────────

    private func save() {
        guard !saving else { return }
        error = nil
        saving = true
        Task { @MainActor in
            do {
                try await submit()
                dismiss()
                onChanged()
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }

    private func submit() async throws {
        let day = Roster.localDay(punch.day)
        func audit(_ action: API.AuditAction, _ description: String) {
            API.audit(
                action, actor: manager, targetID: student.homebaseID, targetName: student.name,
                description: description
            )
        }

        switch (mode, kind) {
        case (.shift, _):
            guard let detail = shiftDetail else {
                throw APIError(message: "This entry is still loading. Please try again.")
            }
            let times = try punch.resolved()
            try await API.updateShift(entryID: detail.id, breakID: detail.breaks.first?.id, times: times)
            audit(.timeclockEdit, "Edited timeclock entry for \(day) (\(Format.hours(times.workedHours)) hrs)")

        case (.de(let entry), _):
            let values = try deValues()
            try await API.updateDeHours(
                id: entry.id, hours: values.hours, module: module, percentage: values.percentage, verified: verified
            )
            audit(.deHoursEdit, "Edited a DE hours entry (\(Format.plainNumber(values.hours)) hrs, \(day))")

        case (.grade(let grade), _):
            let value = try scoreValue()
            try await API.updateGrade(id: grade.id, project: project, category: category, score: value)
            audit(.gradeUpdate, "Edited \(RecordRemoval.gradeLabel(isWS: grade.isWS)) entry (\(project) / \(category), \(day))")

        case (.add, .shift):
            let times = try punch.resolved()
            try await API.addShift(homebaseID: student.homebaseID, day: day, times: times)
            audit(.timeclockAdd, "Added a timeclock entry for \(day) (\(Format.hours(times.workedHours)) hrs)")

        case (.add, .de):
            let values = try deValues()
            try await API.addDeHours(
                homebaseID: student.homebaseID, day: day, hours: values.hours,
                module: module, percentage: values.percentage
            )

        case (.add, .exam), (.add, .ws):
            let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            try await API.addGrade(
                homebaseID: student.homebaseID, day: day, project: project, category: category,
                score: try scoreValue(), notes: trimmedNotes.isEmpty ? nil : trimmedNotes, isWS: kind == .ws
            )
        }
    }

    private func deValues() throws -> (hours: Double, percentage: Double?) {
        guard let amount = EntryInput.amount(hours) else {
            throw APIError(message: "Hours must be a positive number.")
        }
        guard let percent = EntryInput.percentage(percentage) else {
            throw APIError(message: "Percentage must be between 0 and 100.")
        }
        return (amount, percent)
    }

    private func scoreValue() throws -> Double {
        guard let value = EntryInput.amount(score) else {
            throw APIError(message: kind == .ws ? "Percentage is required." : "Score is required.")
        }
        return value
    }

    private func delete() {
        guard !saving else { return }
        error = nil
        saving = true
        Task { @MainActor in
            do {
                switch mode {
                case .de(let entry): try await RecordRemoval.remove(entry, student: student, by: manager)
                case .grade(let grade): try await RecordRemoval.remove(grade, student: student, by: manager)
                case .add, .shift: break
                }
                dismiss()
                onChanged()
            } catch {
                self.error = error.localizedDescription
            }
            saving = false
        }
    }
}
