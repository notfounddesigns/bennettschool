import SwiftUI

/// Everything the management dashboard shows, loaded together.
@MainActor
final class ManagerModel: ObservableObject {
    @Published private(set) var groups: [StudentGroup] = []
    @Published private(set) var needsReview: [NeedsReviewEntry] = []
    @Published private(set) var auditLog: [AuditLogRecord] = []
    @Published private(set) var loading = false
    @Published private(set) var hasLoaded = false
    @Published var notice: String?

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

            groups = Roster.group(employees: try await employees, entries: try await shifts, grades: try await grades)
            needsReview = try await review
            auditLog = try await log
            hasLoaded = true
        } catch is CancellationError {
            // A refresh was interrupted; keep what is on screen.
        } catch {
            notice = "Failed to load the dashboard. Pull down to try again."
        }
    }

    /// Accepts an auto-fixed timesheet as it stands and removes it from the list.
    func markReviewed(_ entry: NeedsReviewEntry, by manager: Student) async {
        do {
            try await API.markReviewed(entryID: entry.id)
            needsReview.removeAll { $0.id == entry.id }
            API.audit(
                .timeclockReviewed, actor: manager,
                targetID: entry.homebaseID, targetName: entry.studentName,
                description: "Marked an auto-fixed timesheet reviewed for \(Format.titleCase(entry.studentName)) (\(entry.date))"
            )
        } catch {
            notice = "Failed to mark this timesheet reviewed."
        }
    }
}
