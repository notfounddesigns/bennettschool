import SwiftUI

/// Everything the management dashboard shows, loaded together.
@MainActor
final class ManagerModel: ObservableObject {
    @Published private(set) var groups: [StudentGroup] = []
    @Published private(set) var needsReview: [NeedsReviewEntry] = []
    @Published private(set) var auditLog: [AuditLogRecord] = []
    @Published private(set) var loading = false
    @Published private(set) var hasLoaded = false
    /// A message for the dashboard to show as a toast.
    @Published var toast: Toast?

    /// Kept so a live refresh can rebuild the roster without refetching them.
    private var grades: [Int: [GradeEntry]] = [:]

    var summary: RosterSummary { Roster.summary(groups) }

    func group(_ homebaseID: Int) -> StudentGroup? {
        groups.first { $0.homebaseID == homebaseID }
    }

    func load() async {
        loading = true
        defer { loading = false }
        do {
            async let employees = API.fetchEmployees()
            async let shifts = API.fetchTimeclockStatus()
            async let grades = API.fetchAllGrades()
            async let review = API.fetchNeedsReview()
            async let log = API.fetchAuditLog()

            // The roster needs students and shifts. The rest is loaded on a
            // best-effort basis so one bad table cannot blank the dashboard.
            let roster = try await employees
            let clock = try await shifts
            var missing: [String] = []
            var gradeMap: [Int: [GradeEntry]] = [:]
            do { gradeMap = try await grades } catch { missing.append("grades") }
            self.grades = gradeMap
            groups = Roster.group(employees: roster, entries: clock, grades: gradeMap)
            do { needsReview = try await review } catch { missing.append("timesheets needing review") }
            do { auditLog = try await log } catch { missing.append("the activity log") }
            if !missing.isEmpty, !Task.isCancelled {
                toast = .error("Could not load \(missing.joined(separator: ", ")). Pull down to try again.")
            }
            hasLoaded = true
        } catch is CancellationError {
            // A refresh was interrupted; keep what is on screen.
        } catch {
            toast = .error("Failed to load the dashboard. Pull down to try again.")
        }
    }

    /// Refreshes what a punch can change: clock status, hours and the
    /// timesheets needing review. Quiet on failure; the next change or a pull
    /// to refresh tries again.
    func refreshLive() async {
        guard hasLoaded, !loading else { return }
        async let employees = API.fetchEmployees()
        async let shifts = API.fetchTimeclockStatus()
        async let review = API.fetchNeedsReview()
        guard let roster = try? await employees, let clock = try? await shifts, !Task.isCancelled else { return }
        groups = Roster.group(employees: roster, entries: clock, grades: grades)
        if let fresh = try? await review, !Task.isCancelled { needsReview = fresh }
    }

    /// Accepts an auto-fixed timesheet as it stands and removes it from the list.
    func markReviewed(_ entry: NeedsReviewEntry, by manager: Student) async {
        do {
            try await API.markReviewed(entryID: entry.id)
            withAnimation(Motion.standard) { needsReview.removeAll { $0.id == entry.id } }
            API.audit(
                .timeclockReviewed, actor: manager,
                targetID: entry.homebaseID, targetName: entry.studentName,
                description: "Marked an auto-fixed timesheet reviewed for \(Format.titleCase(entry.studentName)) (\(entry.date))"
            )
        } catch {
            toast = .error("Failed to mark this timesheet reviewed.")
        }
    }
}
