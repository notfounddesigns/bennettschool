import SwiftUI

struct StudentsListView: View {
    @ObservedObject var model: ManagerModel
    let manager: Student
    @EnvironmentObject private var session: AppSession
    @State private var search = ""

    private var filtered: [StudentGroup] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return model.groups }
        return model.groups.filter { $0.name.lowercased().contains(query) }
    }

    var body: some View {
        ManagementList(model: model, isEmpty: filtered.isEmpty, emptyMessage: "No students found.") {
            if !model.groups.isEmpty {
                Section {
                    SummaryRow(summary: model.summary)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                ForEach(filtered) { group in
                    NavigationLink(value: group.homebaseID) {
                        StudentRow(group: group)
                    }
                    .listRowBackground(Theme.surface)
                }
            }
        }
        .searchable(text: $search, prompt: "Search by name")
        .navigationTitle("Students")
        .navigationDestination(for: Int.self) { studentID in
            ManagedStudentDetailView(model: model, manager: manager, studentID: studentID)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Start Timeclock Kiosk", systemImage: "clock.badge.checkmark") {
                        session.startKiosk(unlockedBy: manager)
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
    }
}

/// Today's headcount by status.
private struct SummaryRow: View {
    let summary: RosterSummary

    var body: some View {
        HStack(spacing: 8) {
            tile(summary.clockedIn, "Clocked in", Theme.sage)
            tile(summary.onBreak, "On break", Theme.blush)
            tile(summary.clockedOut, "Clocked out", Theme.muted)
            tile(summary.notClockedIn, "Not in today", Theme.muted)
        }
    }

    private func tile(_ count: Int, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(color)
                .monospacedDigit()
            Text(label)
                .font(.caption2)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.inputRadius))
        .accessibilityElement(children: .combine)
    }
}

private struct StudentRow: View {
    let group: StudentGroup

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(name: group.name, size: 40, color: group.status.color)

            VStack(alignment: .leading, spacing: 3) {
                Text(Format.titleCase(group.name))
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.cream)
                HStack(spacing: 6) {
                    Text(group.status.label)
                        .foregroundStyle(group.status.color)
                    Text("· \(Format.hours(group.percentComplete, precision: 0))% complete")
                        .foregroundStyle(Theme.muted)
                }
                .font(.footnote)
            }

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
        }
        .padding(.vertical, 2)
    }
}
