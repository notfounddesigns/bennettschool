import Foundation

// ── Roster ────────────────────────────────────────────────────────────────

struct MgmtEmployee: Decodable, Equatable, Identifiable {
    let homebaseID: Int
    let name: String
    let roleID: Int
    let roleName: String
    let totalHours: Double
    let hoursToGraduate: Double
    let percentComplete: Double

    var id: Int { homebaseID }

    enum CodingKeys: String, CodingKey {
        case homebaseID = "homebase_id"
        case name
        case roleID = "role_id"
        case roleName = "role_name"
        case totalHours = "total_hrs"
        case hoursToGraduate = "hrs_to_graduate"
        case percentComplete = "percent_complete"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        homebaseID = try c.decode(Int.self, forKey: .homebaseID)
        name = (try c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        roleID = (try c.decodeIfPresent(Int.self, forKey: .roleID)) ?? 1
        roleName = (try c.decodeIfPresent(String.self, forKey: .roleName)) ?? ""
        totalHours = c.lossyDouble(.totalHours) ?? 0
        hoursToGraduate = c.lossyDouble(.hoursToGraduate) ?? 0
        percentComplete = c.lossyDouble(.percentComplete) ?? 0
    }
}

/// A role a profile can hold, from the `roles` table.
struct Role: Decodable, Equatable, Identifiable {
    let id: Int
    let name: String

    enum CodingKeys: String, CodingKey {
        case id
        case name = "role_name"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = (try c.decodeIfPresent(String.self, forKey: .name)) ?? ""
    }
}

/// One shift from the `timeclock_status` view.
struct TimeclockStatusEntry: Decodable, Equatable, Identifiable {
    let homebaseID: Int
    let name: String
    let date: String          // yyyy-MM-dd
    let clockIn: String
    let clockOut: String?
    let isClockedIn: Bool
    let onBreak: Bool
    let breakStart: String?
    let breakEnd: String?
    let workedHours: Double?
    /// Whether any punch in the shift saved a photo. True when the server
    /// does not say, so the photos button is never hidden by mistake.
    let hasPhoto: Bool

    var id: String { "\(homebaseID)|\(clockIn)" }

    enum CodingKeys: String, CodingKey {
        case homebaseID = "homebase_id"
        case name, date
        case clockIn = "clock_in"
        case clockOut = "clock_out"
        case isClockedIn = "is_clocked_in"
        case onBreak = "on_break"
        case breakStart = "break_start"
        case breakEnd = "break_end"
        case workedHours = "worked_hours"
        case hasPhoto = "has_photo"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        homebaseID = try c.decode(Int.self, forKey: .homebaseID)
        name = (try c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        date = String(((try c.decodeIfPresent(String.self, forKey: .date)) ?? "").prefix(10))
        clockIn = (try c.decodeIfPresent(String.self, forKey: .clockIn)) ?? ""
        clockOut = try c.decodeIfPresent(String.self, forKey: .clockOut)
        isClockedIn = (try c.decodeIfPresent(Bool.self, forKey: .isClockedIn)) ?? false
        onBreak = (try c.decodeIfPresent(Bool.self, forKey: .onBreak)) ?? false
        breakStart = try c.decodeIfPresent(String.self, forKey: .breakStart)
        breakEnd = try c.decodeIfPresent(String.self, forKey: .breakEnd)
        workedHours = c.lossyDouble(.workedHours)
        hasPhoto = (try c.decodeIfPresent(Bool.self, forKey: .hasPhoto)) ?? true
    }
}

/// A student on the roster with their shifts and grades attached.
struct StudentGroup: Equatable, Identifiable {
    let homebaseID: Int
    let name: String
    let roleID: Int
    let roleName: String
    let totalHours: Double
    let hoursToGraduate: Double
    let percentComplete: Double
    let todayEntry: TimeclockStatusEntry?
    let historyEntries: [TimeclockStatusEntry]
    let previousDayHours: Double
    let examGrades: [GradeEntry]
    let wsGrades: [GradeEntry]

    var id: Int { homebaseID }

    var status: ClockStatus {
        guard let today = todayEntry else { return .clockedOut }
        if today.onBreak { return .onBreak }
        return today.isClockedIn ? .clockedIn : .clockedOut
    }

    /// Today's shift first, then older shifts newest first.
    var allEntries: [TimeclockStatusEntry] {
        (todayEntry.map { [$0] } ?? []) + historyEntries
    }

    var asStudent: Student {
        Student(homebaseID: homebaseID, name: name, roleID: roleID)
    }
}

/// Counts shown above the roster.
struct RosterSummary: Equatable {
    var clockedIn = 0
    var onBreak = 0
    var clockedOut = 0
    var notClockedIn = 0
}

// ── Needs attention ───────────────────────────────────────────────────────

/// The problems the nightly check raises for a student's day.
enum AttentionType: String, CaseIterable, Identifiable {
    case noClockIn = "no_clock_in"
    case noClockOut = "no_clock_out"
    case noBreakEnd = "no_break_end"
    case noPunchPhoto = "no_timepunch_image"
    case photoMismatch = "timepunch_image_mismatch"
    case noFaceInPhoto = "no_face_in_photo"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .noClockIn: return "No clock-in"
        case .noClockOut: return "No clock-out"
        case .noBreakEnd: return "Break not ended"
        case .noPunchPhoto: return "Missing punch photo"
        case .photoMismatch: return "Punch photo mismatch"
        case .noFaceInPhoto: return "No face in punch photo"
        }
    }

    /// The label for a raw value, including ones this build does not know.
    static func label(for raw: String) -> String {
        AttentionType(rawValue: raw)?.label ?? raw.replacingOccurrences(of: "_", with: " ").capitalized
    }
}

struct AttentionItem: Decodable, Equatable, Identifiable {
    let id: String
    let homebaseID: Int
    let studentName: String
    let date: String          // yyyy-MM-dd
    let type: String
    let description: String?

    var typeLabel: String { AttentionType.label(for: type) }

    enum CodingKeys: String, CodingKey {
        case id
        case homebaseID = "homebase_id"
        case studentName = "student_name"
        case date, type, description
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.lossyString(.id)
        homebaseID = (try c.decodeIfPresent(Int.self, forKey: .homebaseID)) ?? 0
        studentName = (try c.decodeIfPresent(String.self, forKey: .studentName)) ?? ""
        date = String(((try c.decodeIfPresent(String.self, forKey: .date)) ?? "").prefix(10))
        type = (try c.decodeIfPresent(String.self, forKey: .type)) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description)
    }
}

// ── Needs review ──────────────────────────────────────────────────────────

struct NeedsReviewBreak: Decodable, Equatable {
    let id: String
    let breakStart: String
    let breakEnd: String?
    let autoClosed: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case breakStart = "break_start"
        case breakEnd = "break_end"
        case autoClosed = "auto_closed"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.lossyString(.id)
        breakStart = (try c.decodeIfPresent(String.self, forKey: .breakStart)) ?? ""
        breakEnd = try c.decodeIfPresent(String.self, forKey: .breakEnd)
        autoClosed = (try c.decodeIfPresent(Bool.self, forKey: .autoClosed)) ?? false
    }
}

struct NeedsReviewRow: Decodable {
    let id: String
    let homebaseID: Int
    let date: String
    let clockIn: String
    let clockOut: String?
    let hoursWorked: Double?
    let autoClosed: Bool
    let breaks: [NeedsReviewBreak]

    enum CodingKeys: String, CodingKey {
        case id, date
        case homebaseID = "homebase_id"
        case clockIn = "clock_in"
        case clockOut = "clock_out"
        case hoursWorked = "hours_worked"
        case autoClosed = "auto_closed"
        case breaks = "timeclock_breaks"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.lossyString(.id)
        homebaseID = try c.decode(Int.self, forKey: .homebaseID)
        date = String(((try c.decodeIfPresent(String.self, forKey: .date)) ?? "").prefix(10))
        clockIn = (try c.decodeIfPresent(String.self, forKey: .clockIn)) ?? ""
        clockOut = try c.decodeIfPresent(String.self, forKey: .clockOut)
        hoursWorked = c.lossyDouble(.hoursWorked)
        autoClosed = (try c.decodeIfPresent(Bool.self, forKey: .autoClosed)) ?? false
        breaks = (try c.decodeIfPresent([NeedsReviewBreak].self, forKey: .breaks)) ?? []
    }
}

/// A timesheet the nightly job had to close on the student's behalf.
struct NeedsReviewEntry: Equatable, Identifiable {
    let id: String
    let homebaseID: Int
    let studentName: String
    let date: String
    let clockIn: String
    let clockOut: String?
    let hoursWorked: Double?
    let autoClosed: Bool
    let breaks: [NeedsReviewBreak]

    /// What was fixed automatically, one label per problem.
    var issues: [String] {
        var result: [String] = []
        if autoClosed { result.append("Auto clock-out") }
        if breaks.contains(where: \.autoClosed) { result.append("Auto break end") }
        return result.isEmpty ? ["Auto-fixed"] : result
    }

    /// The break that was auto-closed, or else the first break.
    var reviewBreak: NeedsReviewBreak? {
        breaks.first(where: \.autoClosed) ?? breaks.first
    }
}

struct EntryIDRow: Decodable {
    let entryID: String

    enum CodingKeys: String, CodingKey { case entryID = "entry_id" }

    init(from decoder: Decoder) throws {
        entryID = try decoder.container(keyedBy: CodingKeys.self).lossyString(.entryID)
    }
}

struct ProfileNameRow: Decodable {
    let homebaseID: Int
    let name: String?

    enum CodingKeys: String, CodingKey {
        case homebaseID = "homebase_id"
        case name
    }
}

// ── Activity log ──────────────────────────────────────────────────────────

struct AuditLogRecord: Decodable, Equatable, Identifiable {
    let id: String
    let actorName: String?
    let action: String
    let targetName: String?
    let description: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id, action, description
        case actorName = "actor_name"
        case targetName = "target_name"
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.lossyString(.id)
        actorName = try c.decodeIfPresent(String.self, forKey: .actorName)
        action = (try c.decodeIfPresent(String.self, forKey: .action)) ?? ""
        targetName = try c.decodeIfPresent(String.self, forKey: .targetName)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        createdAt = (try c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
    }

    var actionLabel: String {
        Self.actionLabels[action] ?? action
    }

    private static let actionLabels: [String: String] = [
        "login": "Signed in",
        "logout": "Signed out",
        "grade_update": "Edited a grade entry",
        "grade_remove": "Deleted a grade entry",
        "de_hours_edit": "Edited a DE hours entry",
        "de_hours_remove": "Removed a DE hours entry",
        "timeclock_edit": "Edited a timeclock entry",
        "timeclock_add": "Added a timeclock entry",
        "timeclock_reviewed": "Reviewed an auto-fixed timesheet",
        "role_change": "Updated a student profile",
        "pin_reset": "Reset a PIN",
        "password_reset": "Set a password",
        "password_clear": "Reset a password",
        "student_removed": "Removed a student",
        "student_reactivated": "Reactivated a student",
        "student_purged": "Removed a former student’s records",
        "needs_attention_resolved": "Resolved a Needs Attention item",
        "needs_attention_resolve_all": "Resolved all Needs Attention items",
        "view_as_student": "Viewed a student dashboard",
    ]
}

// ── Roster assembly ───────────────────────────────────────────────────────

enum Roster {
    /// The device's calendar date as yyyy-MM-dd.
    static func localDay(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Attaches shifts and grades to each active student. Students who are
    /// clocked in sort first, then everyone by name.
    static func group(
        employees: [MgmtEmployee],
        entries: [TimeclockStatusEntry],
        grades: [Int: [GradeEntry]],
        now: Date = Date()
    ) -> [StudentGroup] {
        let today = localDay(now)
        let yesterday = localDay(Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now)

        // Shifts for students no longer on the roster are dropped.
        let known = Set(employees.map(\.homebaseID))
        var shifts: [Int: [TimeclockStatusEntry]] = [:]
        for entry in entries where known.contains(entry.homebaseID) {
            shifts[entry.homebaseID, default: []].append(entry)
        }

        return employees
            .map { employee in
                let sorted = (shifts[employee.homebaseID] ?? []).sorted { $0.clockIn > $1.clockIn }
                let history = sorted.filter { $0.date != today }
                let studentGrades = grades[employee.homebaseID] ?? []
                return StudentGroup(
                    homebaseID: employee.homebaseID,
                    name: sorted.first?.name.isEmpty == false ? sorted[0].name : employee.name,
                    roleID: employee.roleID,
                    roleName: employee.roleName,
                    totalHours: employee.totalHours,
                    hoursToGraduate: employee.hoursToGraduate,
                    percentComplete: employee.percentComplete,
                    todayEntry: sorted.first { $0.date == today },
                    historyEntries: history,
                    previousDayHours: history.first { $0.date == yesterday }?.workedHours ?? 0,
                    examGrades: studentGrades.filter { !$0.isWS },
                    wsGrades: studentGrades.filter { $0.isWS }
                )
            }
            .sorted { a, b in
                let aActive = a.todayEntry?.isClockedIn == true
                let bActive = b.todayEntry?.isClockedIn == true
                if aActive != bActive { return aActive }
                return a.name.lowercased() < b.name.lowercased()
            }
    }

    static func summary(_ groups: [StudentGroup]) -> RosterSummary {
        var result = RosterSummary()
        for group in groups {
            guard let today = group.todayEntry else {
                result.notClockedIn += 1
                continue
            }
            if today.onBreak {
                result.onBreak += 1
            } else if today.isClockedIn {
                result.clockedIn += 1
            } else {
                result.clockedOut += 1
            }
        }
        return result
    }
}
