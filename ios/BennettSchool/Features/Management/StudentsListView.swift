import SwiftUI

struct StudentsListView: View {
    @ObservedObject var model: ManagerModel
    let manager: Student
    @Binding var selection: Int?

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var toasts: ToastCenter
    @AppStorage("roster_sort") private var sortRaw = RosterSort.status.rawValue
    @State private var search = ""
    @State private var bucket: RosterBucket?
    @State private var pinTarget: Student?
    @State private var viewAsTarget: Student?
    @State private var addingStudent = false
    @State private var exporting = false

    private var sort: RosterSort { RosterSort(rawValue: sortRaw) ?? .status }

    private var visible: [StudentGroup] {
        Roster.apply(model.groups, search: search, bucket: bucket, sort: sort)
    }

    var body: some View {
        ManagementList(
            model: model,
            isEmpty: visible.isEmpty,
            emptyMessage: bucket == nil ? "No students found." : "No students match this filter.",
            selection: $selection
        ) {
            if !model.groups.isEmpty {
                SummaryRow(summary: model.summary, selected: $bucket)
            }
        } rows: {
            ForEach(visible) { group in
                StudentRow(group: group, flag: Roster.absenceFlag(for: group))
                    .tag(group.homebaseID)
                    .listRowBackground(selection == group.homebaseID ? Theme.surfaceRaised : Theme.surface)
                    .swipeActions(edge: .leading) {
                        Button("View as Student", systemImage: "eye") {
                            StudentActionSheets.recordViewAs(group, by: manager)
                            viewAsTarget = group.asStudent
                        }
                        .tint(Theme.sage)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("Set PIN", systemImage: "circle.grid.3x3") {
                            pinTarget = group.asStudent
                        }
                        .tint(Theme.blush)
                    }
            }
        }
        // Rows slide to their new places when the order changes.
        .animation(Motion.standard, value: sortRaw)
        .searchable(text: $search, prompt: "Search by name")
        .navigationTitle("Students")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add Student", systemImage: "person.badge.plus") { addingStudent = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort by", selection: $sortRaw) {
                        ForEach(RosterSort.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .accessibilityLabel("Sort")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Export Attendance", systemImage: "square.and.arrow.up") { exporting = true }
                        .disabled(model.groups.isEmpty)
                    Button("Start Timeclock Kiosk", systemImage: "clock.badge.checkmark") {
                        session.startKiosk(unlockedBy: manager)
                    }
                    if let kind = BiometricLogin.offeredKind {
                        Button("Turn Off \(kind.label) Sign-In", systemImage: kind.systemImage) {
                            BiometricLogin.disable()
                            toasts.show(.info("\(kind.label) sign-in is turned off."))
                        }
                    }
                    Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        session.signOut()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("Account")
                }
            }
        }
        .modifier(StudentActionSheets(model: model, manager: manager, pinTarget: $pinTarget, viewAsTarget: $viewAsTarget))
        .sheet(isPresented: $exporting) { ExportSheet() }
        .sheet(isPresented: $addingStudent) {
            StudentEditorSheet(manager: manager, mode: .add) { saved, message in
                Task { @MainActor in
                    await model.load()
                    selection = saved.homebaseID
                    model.toast = .success(message)
                }
            }
        }
    }
}

/// Today's headcount by status. Tapping a tile filters the roster to it;
/// tapping it again clears the filter.
private struct SummaryRow: View {
    let summary: RosterSummary
    @Binding var selected: RosterBucket?

    var body: some View {
        HStack(spacing: 8) {
            tile(.clockedIn, summary.clockedIn, Theme.sage)
            tile(.onBreak, summary.onBreak, Theme.blush)
            tile(.clockedOut, summary.clockedOut, Theme.muted)
            tile(.notInToday, summary.notClockedIn, Theme.muted)
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func tile(_ bucket: RosterBucket, _ count: Int, _ color: Color) -> some View {
        let isSelected = selected == bucket
        return Button {
            withAnimation(Motion.standard) { selected = isSelected ? nil : bucket }
        } label: {
            VStack(spacing: 2) {
                Text("\(count)")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(color)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .animation(Motion.standard, value: count)
                Text(bucket.label)
                    .font(.caption2)
                    .foregroundStyle(isSelected ? Theme.cream : Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                isSelected ? Theme.surfaceRaised : Theme.surface,
                in: RoundedRectangle(cornerRadius: Theme.inputRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.inputRadius)
                    .strokeBorder(isSelected ? Theme.blush : Color.clear, lineWidth: 1.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(isSelected ? "Shows all students" : "Shows only these students")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct StudentRow: View {
    let group: StudentGroup
    /// Set when the student has not been in for a while.
    let flag: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                AvatarView(name: group.name, size: 40, color: group.status.color)

                VStack(alignment: .leading, spacing: 3) {
                    Text(Format.titleCase(group.name))
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.cream)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(group.status.label)
                            .font(.footnote)
                            .foregroundStyle(group.status.color)
                            .lineLimit(1)
                        Chip(text: "\(Format.hours(group.percentComplete, precision: 0))%")
                    }
                }
                .layoutPriority(1)

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(Format.hours(group.totalHours, precision: 1)) h")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.cream)
                        .monospacedDigit()
                    Text("\(Format.hours(max(group.hoursToGraduate, 0), precision: 1)) h left")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .monospacedDigit()
                }
                .lineLimit(1)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }

            if let flag {
                // On its own line so it never squeezes the name or hours.
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(flag)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.warning)
                .padding(.leading, 52)
            }
        }
        .padding(.vertical, 2)
    }
}
