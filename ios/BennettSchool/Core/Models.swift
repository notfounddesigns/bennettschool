import Foundation

// ── Identity ──────────────────────────────────────────────────────────────

struct Student: Codable, Equatable {
    let homebaseID: Int
    let name: String
    let roleID: Int

    var isManager: Bool { roleID == Config.managerRoleID }

    enum CodingKeys: String, CodingKey {
        case homebaseID = "homebase_id"
        case name
        case roleID = "role_id"
    }
}

extension Student: Identifiable {
    var id: Int { homebaseID }
}

struct TimeclockStudent: Decodable, Equatable {
    let homebaseID: Int
    let name: String

    enum CodingKeys: String, CodingKey {
        case homebaseID = "homebase_id"
        case name
    }
}

enum LoginOutcome {
    case ok(Student)
    case firstTime(Student)
}

/// A successful sign-in: who it was, and the session token the server issued.
/// The token is nil only if the server could not start a session.
struct SignIn {
    let outcome: LoginOutcome
    let token: String?
}

// ── Student dashboard ─────────────────────────────────────────────────────

struct HourEntry: Equatable {
    let date: String   // yyyy-MM-dd
    let hours: Double
}

struct DeEntry: Equatable, Identifiable {
    let id: Int
    let date: String
    let hours: Double
    let module: String?
    let percentage: Double?
    let verified: Bool
}

struct GradeEntry: Equatable, Identifiable {
    let id: String   // uuid
    let date: String
    let project: String?
    let category: String?
    let score: Double
    let notes: String?
    let isWS: Bool
}

struct CombinedHourRow: Identifiable, Equatable {
    enum Kind: String {
        case inPerson = "In Person"
        case de = "DE"
    }

    let id: String
    let date: String
    let kind: Kind
    let hours: Double
}

struct StudentDashboard: Equatable {
    let totalHours: Double
    let hoursToGraduate: Double
    let percentComplete: Double
    let currentMonthHours: Double
    let currentMonthDeHours: Double
    let inPersonHours: [HourEntry]
    let deHours: [DeEntry]
    let examGrades: [GradeEntry]
    let wsGrades: [GradeEntry]

    /// In-person and DE entries in one list, newest first.
    var combinedHours: [CombinedHourRow] {
        let inPerson = inPersonHours.map {
            CombinedHourRow(id: "ip-\($0.date)", date: $0.date, kind: .inPerson, hours: $0.hours)
        }
        let de = deHours.map {
            CombinedHourRow(id: "de-\($0.id)", date: $0.date, kind: .de, hours: $0.hours)
        }
        return (inPerson + de).sorted { $0.date > $1.date }
    }
}

// ── Timeclock ─────────────────────────────────────────────────────────────

struct ActiveBreak: Equatable {
    let id: String
    let breakStart: Date?
}

struct ActiveSession: Equatable {
    let id: String
    let clockIn: Date?
    let activeBreak: ActiveBreak?
}

enum ClockStatus {
    case clockedOut, clockedIn, onBreak
}

// ── Row shapes returned by PostgREST ──────────────────────────────────────

extension KeyedDecodingContainer {
    /// Postgres `numeric` columns can arrive as a JSON number or a string.
    func lossyDouble(_ key: Key) -> Double? {
        if let value = try? decode(Double.self, forKey: key) { return value }
        if let text = try? decode(String.self, forKey: key) { return Double(text) }
        return nil
    }

    /// uuid and bigint ids both show up across the timeclock tables.
    func lossyString(_ key: Key) throws -> String {
        if let text = try? decode(String.self, forKey: key) { return text }
        return String(try decode(Int.self, forKey: key))
    }
}

struct ProfileRow: Decodable {
    let totalHours: Double
    let hoursToGraduate: Double
    let percentComplete: Double

    enum CodingKeys: String, CodingKey {
        case totalHours = "total_hrs"
        case hoursToGraduate = "hrs_to_graduate"
        case percentComplete = "percent_complete"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totalHours = c.lossyDouble(.totalHours) ?? 0
        hoursToGraduate = c.lossyDouble(.hoursToGraduate) ?? 0
        percentComplete = c.lossyDouble(.percentComplete) ?? 0
    }
}

struct HoursRow: Decodable {
    let date: String?
    let hours: Double

    enum CodingKeys: String, CodingKey { case date, hours }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        hours = c.lossyDouble(.hours) ?? 0
    }
}

struct TimeclockHoursRow: Decodable {
    let date: String?
    let hoursWorked: Double

    enum CodingKeys: String, CodingKey {
        case date
        case hoursWorked = "hours_worked"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        hoursWorked = c.lossyDouble(.hoursWorked) ?? 0
    }
}

struct DeHoursRow: Decodable {
    let id: Int
    let date: String?
    let hours: Double
    let module: String?
    let percentage: Double?
    let verified: Bool

    enum CodingKeys: String, CodingKey { case id, date, hours, module, percentage, verified }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        hours = c.lossyDouble(.hours) ?? 0
        module = try c.decodeIfPresent(String.self, forKey: .module)
        percentage = c.lossyDouble(.percentage)
        verified = (try? c.decodeIfPresent(Bool.self, forKey: .verified)) ?? false
    }

    var entry: DeEntry {
        DeEntry(
            id: id, date: String((date ?? "").prefix(10)), hours: hours,
            module: module, percentage: percentage, verified: verified
        )
    }
}

struct GradeRow: Decodable {
    let id: String
    let homebaseID: Int?
    let date: String?
    let project: String?
    let category: String?
    let score: Double
    let notes: String?
    let gradeType: String?

    enum CodingKeys: String, CodingKey {
        case id, date, project, category, score, notes
        case gradeType = "grade_type"
        case homebaseID = "homebase_id"
    }

    var entry: GradeEntry {
        GradeEntry(
            id: id, date: String((date ?? "").prefix(10)), project: project,
            category: category, score: score, notes: notes, isWS: gradeType == "ws"
        )
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.lossyString(.id)
        homebaseID = try c.decodeIfPresent(Int.self, forKey: .homebaseID)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        project = try c.decodeIfPresent(String.self, forKey: .project)
        category = try c.decodeIfPresent(String.self, forKey: .category)
        score = c.lossyDouble(.score) ?? 0
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        gradeType = try c.decodeIfPresent(String.self, forKey: .gradeType)
    }
}

struct OpenEntryRow: Decodable {
    struct BreakRow: Decodable {
        let id: String
        let breakStart: String?
        let breakEnd: String?

        enum CodingKeys: String, CodingKey {
            case id
            case breakStart = "break_start"
            case breakEnd = "break_end"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.lossyString(.id)
            breakStart = try c.decodeIfPresent(String.self, forKey: .breakStart)
            breakEnd = try c.decodeIfPresent(String.self, forKey: .breakEnd)
        }
    }

    let id: String
    let clockIn: String?
    let breaks: [BreakRow]

    enum CodingKeys: String, CodingKey {
        case id
        case clockIn = "clock_in"
        case breaks = "timeclock_breaks"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.lossyString(.id)
        clockIn = try c.decodeIfPresent(String.self, forKey: .clockIn)
        breaks = (try c.decodeIfPresent([BreakRow].self, forKey: .breaks)) ?? []
    }
}

struct HomebaseIDRow: Decodable {
    let homebaseID: Int

    enum CodingKeys: String, CodingKey { case homebaseID = "homebase_id" }
}
