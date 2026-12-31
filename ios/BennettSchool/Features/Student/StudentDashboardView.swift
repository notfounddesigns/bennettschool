import SwiftUI

@MainActor
final class DashboardModel: ObservableObject {
    @Published private(set) var data: StudentDashboard?
    @Published private(set) var loading = false
    @Published private(set) var error: String?

    func load(_ homebaseID: Int) async {
        loading = true
        defer { loading = false }
        do {
            data = try await API.fetchDashboard(homebaseID)
            error = nil
        } catch is CancellationError {
            // A refresh was interrupted; keep what is on screen.
        } catch {
            self.error = "Failed to load dashboard data."
        }
    }
}

struct StudentDashboardView: View {
    let student: Student
    /// Set when a manager is viewing this student's dashboard read-only.
    var onExitViewAs: (() -> Void)? = nil
    @EnvironmentObject private var session: AppSession
    @StateObject private var model = DashboardModel()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showingChangePin = false
    @State private var notice: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if onExitViewAs != nil {
                        Label("Viewing as student. Nothing here can be changed.", systemImage: "eye")
                            .font(.footnote)
                            .foregroundStyle(Theme.blush)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    profileHeader

                    if let error = model.error {
                        VStack(alignment: .leading, spacing: 12) {
                            ErrorText(message: error)
                            Button("Try Again") { Task { await model.load(student.homebaseID) } }
                                .buttonStyle(SecondaryButtonStyle())
                        }
                        .card()
                    }

                    if sizeClass == .regular {
                        // iPad: totals on the left, this month and the record
                        // lists on the right, rather than one narrow column.
                        HStack(alignment: .top, spacing: 16) {
                            progressCard
                            VStack(spacing: 16) {
                                monthCards
                                tableLinks
                            }
                        }
                    } else {
                        progressCard
                        monthCards
                        tableLinks
                    }
                }
                .frame(maxWidth: sizeClass == .regular ? Theme.wideContentWidth : Theme.contentWidth)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background.ignoresSafeArea())
            .refreshable { await model.load(student.homebaseID) }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onExitViewAs {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Done", action: onExitViewAs)
                    }
                } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Change PIN", systemImage: "circle.grid.3x3") { showingChangePin = true }
                        if let kind = BiometricLogin.offeredKind {
                            Button("Turn Off \(kind.label) Sign-In", systemImage: kind.systemImage) {
                                BiometricLogin.disable()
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
            }
            .overlay {
                if model.loading && model.data == nil {
                    ProgressView().tint(Theme.blush)
                }
            }
        }
        .task { await model.load(student.homebaseID) }
        .sheet(isPresented: $showingChangePin) {
            ChangePinView(student: student) { message in notice = message }
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    // ── Sections ──────────────────────────────────────────────────────────

    private var profileHeader: some View {
        HStack(spacing: 14) {
            AvatarView(name: student.name, size: 52)
            Text(Format.titleCase(student.name))
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.cream)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var progressCard: some View {
        let percent = model.data?.percentComplete ?? 0
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 18) {
                ProgressRing(
                    fraction: percent / 100,
                    label: model.data == nil ? "—" : "\(Format.hours(min(max(percent, 0), 100), precision: 0))%"
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text("TOTAL HRS")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.muted)
                    Text(model.data.map { Format.hours($0.totalHours) } ?? "—")
                        .font(.system(size: 34, weight: .semibold, design: .serif))
                        .foregroundStyle(Theme.cream)
                        .monospacedDigit()
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    Text(remainingText)
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
            }

            if let projection {
                Divider().overlay(Theme.border)
                VStack(alignment: .leading, spacing: 3) {
                    Label("On pace to finish in \(Format.monthYear(projection.date))", systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.cream)
                    Text("Based on \(Format.hours(projection.weeklyHours, precision: 1)) h a week over the last 4 weeks.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .card()
    }

    /// Where the student's recent pace would put their finish date.
    private var projection: GraduationProjection? {
        model.data.flatMap { Pace.projection(rows: $0.combinedHours, hoursRemaining: $0.hoursToGraduate) }
    }

    private var remainingText: String {
        guard let data = model.data else { return "— h remaining" }
        if data.hoursToGraduate <= 0 { return "Graduated 🎉🎉" }
        return "\(Format.hours(data.hoursToGraduate)) h remaining of 1,500"
    }

    private var monthCards: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("THIS MONTH")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.muted)
            HStack(spacing: 12) {
                StatCard(title: "In Person", value: model.data.map { Format.hours($0.currentMonthHours) })
                StatCard(title: "DE Hours", value: model.data.map { Format.hours($0.currentMonthDeHours) })
            }
        }
    }

    private var tableLinks: some View {
        VStack(spacing: 0) {
            NavigationLink {
                HoursListView(rows: model.data?.combinedHours ?? [])
            } label: {
                LinkRow(title: "Hours", systemImage: "clock")
            }
            Divider().overlay(Theme.border)
            NavigationLink {
                GradesListView(title: "Exam Grades", grades: model.data?.examGrades ?? [], style: .letter)
            } label: {
                LinkRow(title: "Exam Grades", systemImage: "checkmark.seal")
            }
            Divider().overlay(Theme.border)
            NavigationLink {
                GradesListView(title: "WS Grades", grades: model.data?.wsGrades ?? [], style: .percentage)
            } label: {
                LinkRow(title: "WS Grades", systemImage: "percent")
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .disabled(model.data == nil)
    }
}

private struct StatCard: View {
    let title: String
    let value: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(Theme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value ?? "—")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.cream)
                    .monospacedDigit()
                Text("h")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

private struct LinkRow: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(Theme.blush)
                .frame(width: 24)
            Text(title)
                .foregroundStyle(Theme.cream)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}
