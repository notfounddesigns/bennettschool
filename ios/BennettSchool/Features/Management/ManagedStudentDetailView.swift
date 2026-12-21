import SwiftUI

/// One student as a manager sees them: progress, shifts, DE hours and grades,
/// with account actions in the toolbar.
struct ManagedStudentDetailView: View {
    enum Panel: String, CaseIterable, Identifiable {
        case timeclock = "Timeclock"
        case de = "DE"
        case exam = "Exam"
        case ws = "WS"

        var id: String { rawValue }
    }

    @ObservedObject var model: ManagerModel
    let manager: Student
    let studentID: Int

    @EnvironmentObject private var session: AppSession
    @State private var panel: Panel = .timeclock
    @State private var deHours: [DeEntry]?
    @State private var pinTarget: Student?
    @State private var viewAsTarget: Student?
    @State private var confirmingReset = false

    var body: some View {
        Group {
            if let group = model.group(studentID) {
                content(group)
            } else {
                Text("This student is no longer on the roster.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.background.ignoresSafeArea())
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { deHours = try? await API.fetchDeHours(studentID) }
    }

    private func content(_ group: StudentGroup) -> some View {
        ManagementList(model: model, isEmpty: false, emptyMessage: "") {
            VStack(spacing: 12) {
                header(group)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))

                Picker("Records", selection: $panel) {
                    ForEach(Panel.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        } rows: {
            Group { records(group) }
                .listRowBackground(Theme.surface)
        }
        .navigationTitle(Format.titleCase(group.name))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("View as Student", systemImage: "eye") {
                        StudentActionSheets.recordViewAs(group, by: manager)
                        viewAsTarget = group.asStudent
                    }
                    Button("Set PIN", systemImage: "circle.grid.3x3") { pinTarget = group.asStudent }
                    Button("Reset Password", systemImage: "key", role: .destructive) { confirmingReset = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("Student actions")
                }
            }
        }
        .confirmationDialog(
            "Reset password for \(Format.titleCase(group.name))?",
            isPresented: $confirmingReset,
            titleVisibility: .visible
        ) {
            Button("Reset Password", role: .destructive) { resetPassword(group) }
        } message: {
            Text("They will be prompted to set a new password on next login.")
        }
        .modifier(StudentActionSheets(model: model, manager: manager, pinTarget: $pinTarget, viewAsTarget: $viewAsTarget))
    }

    // ── Records ───────────────────────────────────────────────────────────

    /// The selected panel's rows. Shifts and DE hours are split into months
    /// with a total; grade panels lead with the average.
    @ViewBuilder
    private func records(_ group: StudentGroup) -> some View {
        switch panel {
        case .timeclock:
            if group.allEntries.isEmpty { emptyRow("No time punch entries.") }
            ForEach(Sections.byMonth(group.allEntries, date: \.date, hours: { $0.workedHours ?? 0 })) { month in
                Section {
                    ForEach(month.items) { ShiftRow(entry: $0) }
                } header: {
                    SectionHeader(title: month.title, detail: "\(Format.hours(month.totalHours, precision: 1)) hrs")
                }
            }
        case .de:
            if let deHours {
                if deHours.isEmpty { emptyRow("No DE hours entries.") }
                ForEach(Sections.byMonth(deHours, date: \.date, hours: \.hours)) { month in
                    Section {
                        ForEach(month.items) { DeHoursRowView(entry: $0) }
                    } header: {
                        SectionHeader(title: month.title, detail: "\(Format.hours(month.totalHours, precision: 1)) hrs")
                    }
                }
            } else {
                emptyRow("Loading…")
            }
        case .exam:
            gradeSection(group.examGrades, style: .letter, empty: "No exam grade entries.")
        case .ws:
            gradeSection(group.wsGrades, style: .percentage, empty: "No WS grade entries.")
        }
    }

    @ViewBuilder
    private func gradeSection(_ grades: [GradeEntry], style: GradesListView.Style, empty: String) -> some View {
        if let average = Pace.average(grades) {
            Section {
                ForEach(grades) { GradeRowView(grade: $0, style: style) }
            } header: {
                SectionHeader(
                    title: grades.count == 1 ? "1 grade" : "\(grades.count) grades",
                    detail: "Average \(GradesListView.averageText(average, style: style))"
                )
            }
        } else {
            emptyRow(empty)
        }
    }

    private func header(_ group: StudentGroup) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AvatarView(name: group.name, size: 52, color: group.status.color)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Format.titleCase(group.name))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.cream)
                    Text([group.roleName, group.status.label].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }

            VStack(spacing: 6) {
                HStack {
                    Text("Progress")
                    Spacer()
                    Text("\(Format.hours(group.percentComplete, precision: 1))%")
                        .monospacedDigit()
                }
                .font(.footnote)
                .foregroundStyle(Theme.muted)

                ProgressView(value: min(max(group.percentComplete / 100, 0), 1))
                    .tint(Theme.blush)

                HStack {
                    Text("\(Format.hours(max(group.hoursToGraduate, 0))) hrs to graduate")
                    Spacer()
                    Text("\(Format.hours(group.totalHours)) total hrs")
                }
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .monospacedDigit()
            }
        }
        .padding(.vertical, 6)
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 12)
    }

    // ── Actions ───────────────────────────────────────────────────────────

    private func resetPassword(_ group: StudentGroup) {
        Task { @MainActor in
            do {
                try await API.clearPassword(group.homebaseID)
                API.audit(
                    .passwordClear, actor: manager, targetID: group.homebaseID, targetName: group.name,
                    description: "Reset password for \(Format.titleCase(group.name))"
                )
                model.notice = "Password reset for \(Format.titleCase(group.name))."
            } catch {
                model.notice = error.localizedDescription
            }
        }
    }
}

// ── Rows ──────────────────────────────────────────────────────────────────

private struct ShiftRow: View {
    let entry: TimeclockStatusEntry

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Format.simpleDate(entry.date))
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.cream)
                Text(entry.clockOut == nil
                     ? "In at \(Format.punchTime(entry.clockIn)), not clocked out"
                     : "\(Format.punchTime(entry.clockIn)) – \(Format.punchTime(entry.clockOut))")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                if entry.breakStart != nil {
                    Text(entry.breakEnd == nil
                         ? "On break since \(Format.punchTime(entry.breakStart))"
                         : "Break \(Format.punchTime(entry.breakStart)) – \(Format.punchTime(entry.breakEnd))")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 8)
            Text("\(Format.hours(entry.workedHours ?? 0, precision: 1)) hrs")
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.cream)
                .monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct DeHoursRowView: View {
    let entry: DeEntry

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.module?.isEmpty == false ? entry.module! : "—")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.cream)
                Text(details)
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            Text("\(Format.hours(entry.hours, precision: 1)) hrs")
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.cream)
                .monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        var parts = [Format.simpleDate(entry.date)]
        if let percentage = entry.percentage { parts.append("\(Format.plainNumber(percentage))%") }
        parts.append(entry.verified ? "Verified" : "Not verified")
        return parts.joined(separator: " · ")
    }
}

// ── Set PIN ───────────────────────────────────────────────────────────────

/// The Set PIN sheet and the read-only student dashboard, shared by the
/// roster's swipe actions and the student detail menu.
struct StudentActionSheets: ViewModifier {
    @ObservedObject var model: ManagerModel
    let manager: Student
    @Binding var pinTarget: Student?
    @Binding var viewAsTarget: Student?
    @EnvironmentObject private var session: AppSession

    func body(content: Content) -> some View {
        content
            .sheet(item: $pinTarget) { student in
                SetPinSheet(student: student, manager: manager) { model.notice = $0 }
            }
            .fullScreenCover(item: $viewAsTarget) { student in
                StudentDashboardView(student: student, onExitViewAs: { viewAsTarget = nil })
                    .environmentObject(session)
                    .preferredColorScheme(.dark)
                    .tint(Theme.blush)
            }
    }

    static func recordViewAs(_ group: StudentGroup, by manager: Student) {
        API.audit(
            .viewAsStudent, actor: manager, targetID: group.homebaseID, targetName: group.name,
            description: "\(manager.name) viewed \(group.name)'s dashboard"
        )
    }
}

/// A manager sets a student's kiosk PIN without needing the current one.
private struct SetPinSheet: View {
    let student: Student
    let manager: Student
    let onSaved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Choose a 6-digit timeclock PIN for \(Format.titleCase(student.name)).")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)

                    TextField("6-digit PIN", text: $pin)
                        .keyboardType(.numberPad)
                        .fieldStyle()
                        .onChange(of: pin) { _, value in
                            let digits = String(value.filter(\.isNumber).prefix(Config.pinLength))
                            if digits != value { pin = digits }
                        }

                    ErrorText(message: error)

                    Button(action: submit) {
                        LoadingLabel(title: "Set PIN", loading: loading)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(loading)
                }
                .frame(maxWidth: Theme.formWidth)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Set PIN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func submit() {
        guard pin.count == Config.pinLength, pin.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            error = "PIN must be exactly 6 digits (numbers only)."
            return
        }
        error = nil
        loading = true
        Task { @MainActor in
            do {
                try await API.setPin(student.homebaseID, pin: pin)
                API.audit(
                    .pinReset, actor: manager, targetID: student.homebaseID, targetName: student.name,
                    description: "Set PIN for \(Format.titleCase(student.name))"
                )
                dismiss()
                onSaved("PIN set for \(Format.titleCase(student.name)).")
            } catch {
                self.error = error.localizedDescription
            }
            loading = false
        }
    }
}
