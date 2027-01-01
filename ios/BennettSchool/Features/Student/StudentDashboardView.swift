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
    @EnvironmentObject private var toasts: ToastCenter
    @StateObject private var model = DashboardModel()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showingChangePin = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if onExitViewAs != nil {
                        Label("Viewing as student. Nothing here can be changed.", systemImage: "eye")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Theme.blush)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.blush.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.inputRadius))
                    }
                    profileHeader
                        .appear(0)

                    if let error = model.error {
                        VStack(alignment: .leading, spacing: 12) {
                            ErrorText(message: error)
                            Button("Try Again") { Task { await model.load(student.homebaseID) } }
                                .buttonStyle(SecondaryButtonStyle())
                        }
                        .card()
                        .transition(.opacity)
                    }

                    if sizeClass == .regular {
                        // iPad: totals on the left, this month and the record
                        // lists on the right, rather than one narrow column.
                        HStack(alignment: .top, spacing: 16) {
                            progressCard
                                .appear(1)
                            VStack(spacing: 16) {
                                monthCards
                                tableLinks
                            }
                            .appear(2)
                        }
                    } else {
                        progressCard
                            .appear(1)
                        monthCards
                            .appear(2)
                        tableLinks
                            .appear(3)
                    }
                }
                .animation(Motion.standard, value: model.error)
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
            }
            .overlay {
                if model.loading && model.data == nil {
                    ProgressView().tint(Theme.blush)
                        .transition(.opacity)
                }
            }
            .animation(Motion.standard, value: model.data == nil)
        }
        .task { await model.load(student.homebaseID) }
        .sheet(isPresented: $showingChangePin) {
            ChangePinView(student: student) { message in toasts.show(.success(message)) }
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
                        .contentTransition(.numericText(value: model.data?.totalHours ?? 0))
                        .animation(Motion.standard, value: model.data?.totalHours)
                    remainingChip
                }
                Spacer(minLength: 0)
            }

            if let projection {
                Divider().overlay(Theme.border)
                VStack(alignment: .leading, spacing: 3) {
                    Label("On pace to finish in \(Format.monthYear(projection.date))", systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.cream)
                    HStack(spacing: 8) {
                        Chip(text: "\(Format.hours(projection.weeklyHours, precision: 1)) h a week", systemImage: "speedometer", color: Theme.blush)
                        Text("over the last 4 weeks")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.top, 5)
                    .accessibilityElement(children: .combine)
                }
                .transition(.opacity)
            }
        }
        .card()
        .animation(Motion.standard, value: projection != nil)
    }

    /// Where the student's recent pace would put their finish date.
    private var projection: GraduationProjection? {
        model.data.flatMap { Pace.projection(rows: $0.combinedHours, hoursRemaining: $0.hoursToGraduate) }
    }

    @ViewBuilder
    private var remainingChip: some View {
        if let data = model.data {
            if data.hoursToGraduate <= 0 {
                Chip(text: "Graduated 🎉", systemImage: "graduationcap.fill", color: Theme.sage)
            } else {
                HStack(spacing: 6) {
                    Chip(text: "\(Format.hours(data.hoursToGraduate)) h left", systemImage: "flag.checkered")
                    Text("of 1,500")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        } else {
            Chip(text: "— h remaining", color: Theme.muted)
        }
    }

    private var monthCards: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("THIS MONTH")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.muted)
            HStack(spacing: 12) {
                StatCard(title: "In Person", systemImage: "person.fill", color: Theme.sage, value: model.data?.currentMonthHours)
                StatCard(title: "DE Hours", systemImage: "laptopcomputer", color: Theme.blush, value: model.data?.currentMonthDeHours)
            }
        }
    }

    private var tableLinks: some View {
        VStack(spacing: 0) {
            NavigationLink {
                HoursListView(rows: model.data?.combinedHours ?? [])
            } label: {
                LinkRow(title: "Hours", systemImage: "clock", figure: model.data.map { "\($0.combinedHours.count)" })
            }
            Divider().overlay(Theme.border)
            NavigationLink {
                GradesListView(title: "Exam Grades", grades: model.data?.examGrades ?? [], style: .letter)
            } label: {
                LinkRow(
                    title: "Exam Grades", systemImage: "checkmark.seal",
                    figure: average(model.data?.examGrades, style: .letter)
                )
            }
            Divider().overlay(Theme.border)
            NavigationLink {
                GradesListView(title: "WS Grades", grades: model.data?.wsGrades ?? [], style: .percentage)
            } label: {
                LinkRow(
                    title: "WS Grades", systemImage: "percent",
                    figure: average(model.data?.wsGrades, style: .percentage)
                )
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay { RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.border) }
        .disabled(model.data == nil)
    }

    /// A grade list's average, for the chip on its row.
    private func average(_ grades: [GradeEntry]?, style: GradesListView.Style) -> String? {
        grades.flatMap { Pace.average($0) }.map { GradesListView.averageText($0, style: style) }
    }
}

private struct StatCard: View {
    let title: String
    let systemImage: String
    let color: Color
    let value: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                    .frame(width: 26, height: 26)
                    .background(color.opacity(0.15), in: Circle())
                    .accessibilityHidden(true)
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value.map { Format.hours($0) } ?? "—")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.cream)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: value ?? 0))
                    .animation(Motion.standard, value: value)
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
    /// A count or an average shown before the chevron.
    var figure: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(Theme.blush)
                .frame(width: 24)
            Text(title)
                .foregroundStyle(Theme.cream)
            Spacer()
            if let figure {
                Chip(text: figure)
                    .transition(.opacity)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}
