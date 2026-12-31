import Foundation

/// One shift with the ids needed to edit it and the photos taken at each punch.
struct ShiftDetail: Equatable {
    struct Break: Equatable {
        let id: String
        let start: String?
        let end: String?
        let startPhotoPath: String?
        let endPhotoPath: String?
    }

    let id: String
    let clockIn: String
    let clockOut: String?
    let clockInPhotoPath: String?
    let clockOutPhotoPath: String?
    /// Oldest first.
    let breaks: [Break]

    /// Every punch photo saved with the shift, in the order they were taken.
    var photos: [PunchPhoto] {
        var result: [PunchPhoto] = []
        func add(_ label: String, _ time: String?, _ path: String?) {
            guard let path, !path.isEmpty else { return }
            result.append(PunchPhoto(label: label, time: time, path: path))
        }
        add("Clock In", clockIn, clockInPhotoPath)
        for (index, pause) in breaks.enumerated() {
            let number = breaks.count > 1 ? " \(index + 1)" : ""
            add("Break\(number) Start", pause.start, pause.startPhotoPath)
            add("Break\(number) End", pause.end, pause.endPhotoPath)
        }
        add("Clock Out", clockOut, clockOutPhotoPath)
        return result
    }
}

struct PunchPhoto: Equatable, Identifiable {
    let label: String
    let time: String?
    let path: String

    var id: String { path }
}

struct ShiftDetailRow: Decodable {
    struct BreakRow: Decodable {
        let id: String
        let breakStart: String?
        let breakEnd: String?
        let startPhotoPath: String?
        let endPhotoPath: String?

        enum CodingKeys: String, CodingKey {
            case id
            case breakStart = "break_start"
            case breakEnd = "break_end"
            case startPhotoPath = "break_start_photo_path"
            case endPhotoPath = "break_end_photo_path"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.lossyString(.id)
            breakStart = try c.decodeIfPresent(String.self, forKey: .breakStart)
            breakEnd = try c.decodeIfPresent(String.self, forKey: .breakEnd)
            startPhotoPath = try c.decodeIfPresent(String.self, forKey: .startPhotoPath)
            endPhotoPath = try c.decodeIfPresent(String.self, forKey: .endPhotoPath)
        }
    }

    let id: String
    let clockIn: String
    let clockOut: String?
    let clockInPhotoPath: String?
    let clockOutPhotoPath: String?
    let breaks: [BreakRow]

    enum CodingKeys: String, CodingKey {
        case id
        case clockIn = "clock_in"
        case clockOut = "clock_out"
        case clockInPhotoPath = "clock_in_photo_path"
        case clockOutPhotoPath = "clock_out_photo_path"
        case breaks = "timeclock_breaks"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.lossyString(.id)
        clockIn = (try c.decodeIfPresent(String.self, forKey: .clockIn)) ?? ""
        clockOut = try c.decodeIfPresent(String.self, forKey: .clockOut)
        clockInPhotoPath = try c.decodeIfPresent(String.self, forKey: .clockInPhotoPath)
        clockOutPhotoPath = try c.decodeIfPresent(String.self, forKey: .clockOutPhotoPath)
        breaks = (try c.decodeIfPresent([BreakRow].self, forKey: .breaks)) ?? []
    }

    var detail: ShiftDetail {
        ShiftDetail(
            id: id, clockIn: clockIn, clockOut: clockOut,
            clockInPhotoPath: clockInPhotoPath, clockOutPhotoPath: clockOutPhotoPath,
            breaks: breaks
                .sorted { ($0.breakStart ?? "") < ($1.breakStart ?? "") }
                .map {
                    ShiftDetail.Break(
                        id: $0.id, start: $0.breakStart, end: $0.breakEnd,
                        startPhotoPath: $0.startPhotoPath, endPhotoPath: $0.endPhotoPath
                    )
                }
        )
    }
}

/// The changes a manager can make to a student's records. Each mirrors a
/// function in the web app's `src/lib/api.ts`.
extension API {
    // ── Shifts ────────────────────────────────────────────────────────────

    /// Looks a shift up by student and clock-in time, which is how the
    /// roster's shift rows identify themselves.
    static func fetchShiftDetail(homebaseID: Int, clockIn: String) async throws -> ShiftDetail? {
        let rows: [ShiftDetailRow] = try await db.select("timeclock_entries", [
            .select("id,clock_in,clock_out,clock_in_photo_path,clock_out_photo_path,"
                + "timeclock_breaks(id,break_start,break_end,break_start_photo_path,break_end_photo_path)"),
            .eq("homebase_id", homebaseID),
            .eq("clock_in", clockIn),
            URLQueryItem(name: "limit", value: "1"),
        ])
        return rows.first?.detail
    }

    static func punchPhotoData(_ path: String) async throws -> Data {
        try await db.download(bucket: Config.punchPhotosBucket, path: path)
    }

    static func addShift(homebaseID: Int, day: String, times: PunchDraft.Times) async throws {
        struct Body: Encodable {
            let homebase_id: Int
            let date: String
            let clock_in: String
            let clock_out: String
        }
        struct Created: Decodable {
            let id: String
            enum CodingKeys: String, CodingKey { case id }
            init(from decoder: Decoder) throws {
                id = try decoder.container(keyedBy: CodingKeys.self).lossyString(.id)
            }
        }
        let created: Created
        do {
            created = try await db.insertReturning("timeclock_entries", Body(
                homebase_id: homebaseID, date: day,
                clock_in: Format.isoString(times.clockIn), clock_out: Format.isoString(times.clockOut)
            ))
        } catch {
            throw APIError(message: "Failed to add timeclock entry")
        }
        try await saveBreak(entryID: created.id, breakID: nil, times: times)
    }

    /// Saves new times for a shift. Editing a shift counts as reviewing it,
    /// so any auto-fixed flags are cleared too.
    static func updateShift(entryID: String, breakID: String?, times: PunchDraft.Times) async throws {
        struct Body: Encodable {
            let clock_in: String
            let clock_out: String
        }
        do {
            try await db.update(
                "timeclock_entries", matching: [.eq("id", entryID)],
                Body(clock_in: Format.isoString(times.clockIn), clock_out: Format.isoString(times.clockOut))
            )
        } catch {
            throw APIError(message: "Failed to update timeclock entry")
        }
        try await saveBreak(entryID: entryID, breakID: breakID, times: times)
        try? await markReviewed(entryID: entryID)
    }

    /// Creates or updates the shift's break. A break cannot be removed.
    private static func saveBreak(entryID: String, breakID: String?, times: PunchDraft.Times) async throws {
        guard let start = times.breakStart, let end = times.breakEnd else { return }
        struct Update: Encodable {
            let break_start: String
            let break_end: String
        }
        struct Insert: Encodable {
            let entry_id: String
            let break_start: String
            let break_end: String
        }
        do {
            if let breakID {
                try await db.update(
                    "timeclock_breaks", matching: [.eq("id", breakID)],
                    Update(break_start: Format.isoString(start), break_end: Format.isoString(end))
                )
            } else {
                try await db.insert("timeclock_breaks", Insert(
                    entry_id: entryID, break_start: Format.isoString(start), break_end: Format.isoString(end)
                ))
            }
        } catch {
            throw APIError(message: "The shift was saved, but its break could not be.")
        }
    }

    // ── DE hours ──────────────────────────────────────────────────────────

    static func addDeHours(homebaseID: Int, day: String, hours: Double, module: String, percentage: Double?) async throws {
        struct Body: Encodable {
            let homebase_id: Int
            let date: String
            let hours: Double
            let module: String
            let percentage: Double?
            let verified = true
        }
        do {
            try await db.insert("de_hours", Body(
                homebase_id: homebaseID, date: day, hours: hours, module: module, percentage: percentage
            ))
        } catch {
            throw APIError(message: "Could not save. Please try again.")
        }
    }

    static func updateDeHours(id: Int, hours: Double, module: String, percentage: Double?, verified: Bool) async throws {
        struct Body: Encodable {
            let hours: Double
            let module: String
            let percentage: Double?
            let verified: Bool

            enum CodingKeys: String, CodingKey { case hours, module, percentage, verified }

            // A cleared percentage must be sent as null, not left out.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(hours, forKey: .hours)
                try c.encode(module, forKey: .module)
                try c.encode(percentage, forKey: .percentage)
                try c.encode(verified, forKey: .verified)
            }
        }
        do {
            try await db.update(
                "de_hours", matching: [.eq("id", id)],
                Body(hours: hours, module: module, percentage: percentage, verified: verified)
            )
        } catch {
            throw APIError(message: "Failed to update DE hours entry")
        }
    }

    /// Hides the entry everywhere. The row itself is kept.
    static func removeDeHours(id: Int) async throws {
        do {
            try await db.update("de_hours", matching: [.eq("id", id)], Deactivate())
        } catch {
            throw APIError(message: "Failed to delete DE hours")
        }
    }

    // ── Grades ────────────────────────────────────────────────────────────

    static func addGrade(
        homebaseID: Int, day: String, project: String, category: String,
        score: Double, notes: String?, isWS: Bool
    ) async throws {
        struct Body: Encodable {
            let homebase_id: Int
            let date: String
            let project: String
            let category: String
            let score: Double
            let notes: String?
            let grade_type: String
        }
        do {
            try await db.insert("grades", Body(
                homebase_id: homebaseID, date: day, project: project, category: category,
                score: score, notes: notes, grade_type: isWS ? "ws" : "exam"
            ))
        } catch {
            throw APIError(message: "Could not save. Please try again.")
        }
    }

    static func updateGrade(id: String, project: String, category: String, score: Double) async throws {
        struct Body: Encodable {
            let project: String
            let category: String
            let score: Double
        }
        do {
            try await db.update(
                "grades", matching: [.eq("id", id), .eq("is_active", "true")],
                Body(project: project, category: category, score: score)
            )
        } catch {
            throw APIError(message: "Could not save. Please try again.")
        }
    }

    /// Hides the grade everywhere. The row itself is kept.
    static func removeGrade(id: String) async throws {
        do {
            try await db.update("grades", matching: [.eq("id", id)], Deactivate())
        } catch {
            throw APIError(message: "Failed to delete grade")
        }
    }

    // ── Students ──────────────────────────────────────────────────────────

    /// The password a newly added student signs in with the first time.
    static let defaultStudentPassword = "Welcome123"

    static func fetchRoles() async throws -> [Role] {
        do {
            return try await db.select("roles", [.select("id,role_name"), .order("id", descending: false)])
        } catch {
            throw APIError(message: "Failed to load roles")
        }
    }

    /// Creates a profile with the default password. A student added here has
    /// no Homebase record, so the id is the current time in milliseconds, as
    /// on the web.
    static func addStudent(name: String, roleID: Int) async throws -> Student {
        let student = Student(
            homebaseID: Int(Date().timeIntervalSince1970 * 1000), name: name, roleID: roleID
        )
        do {
            try await setPassword(for: student, password: defaultStudentPassword)
            try await updateStudentRole(student.homebaseID, roleID: roleID)
        } catch {
            throw APIError(message: "Could not add student. Please try again.")
        }
        return student
    }

    static func updateStudentName(_ homebaseID: Int, name: String) async throws {
        struct Body: Encodable { let name: String }
        do {
            try await db.update("profiles", matching: [.eq("homebase_id", homebaseID)], Body(name: name))
        } catch {
            throw APIError(message: "Failed to update name")
        }
    }

    static func updateStudentRole(_ homebaseID: Int, roleID: Int) async throws {
        struct Body: Encodable { let role_id: Int }
        do {
            try await db.update("profiles", matching: [.eq("homebase_id", homebaseID)], Body(role_id: roleID))
        } catch {
            throw APIError(message: "Failed to update role")
        }
    }

    /// Takes the student off the roster. Their profile and hours are kept.
    static func removeStudent(_ homebaseID: Int) async throws {
        do {
            try await db.update("profiles", matching: [.eq("homebase_id", homebaseID)], Deactivate())
        } catch {
            throw APIError(message: "Failed to remove student")
        }
    }

    private struct Deactivate: Encodable {
        let is_active = false
    }
}
