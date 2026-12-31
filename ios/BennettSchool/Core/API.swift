import Foundation

/// Every backend call the student app and kiosk make. Each function mirrors
/// one in the web app's `src/lib/api.ts`, so the two clients stay comparable.
enum API {
    static var db: SupabaseREST { .shared }

    // ── Sign-in ───────────────────────────────────────────────────────────

    static func login(first: String, last: String, password: String) async throws -> SignIn {
        struct Body: Encodable {
            let first_name: String
            let last_name: String
            let password: String
        }
        struct Response: Decodable {
            struct Nested: Decodable { let error: String? }
            let result: String?
            let student: Student?
            let token: String?
            let data: Nested?
            let error: String?
        }

        let (data, status) = try await db.invoke(
            "auth-login",
            Body(first_name: first.lowercased(), last_name: last.lowercased(), password: password)
        )
        let response = try? JSONDecoder().decode(Response.self, from: data)
        guard (200..<300).contains(status), let student = response?.student else {
            throw APIError(message: response?.data?.error ?? response?.error ?? "Login failed. Please try again.")
        }
        return SignIn(
            outcome: response?.result == "first_time" ? .firstTime(student) : .ok(student),
            token: response?.token
        )
    }

    /// The account behind the saved session token, as the server sees it now.
    /// Nil when the token is missing, expired or belongs to a removed account.
    /// Throws on network failure so the caller can tell "signed out" apart
    /// from "offline".
    static func sessionStudent() async throws -> Student? {
        struct Body: Encodable { let session_token: String }
        struct Response: Decodable { let student: Student? }
        guard let token = Keychain.sessionToken else { return nil }
        let (data, status) = try await db.invoke("auth-session", Body(session_token: token))
        if status == 401 { return nil }
        guard (200..<300).contains(status) else {
            throw APIError(message: "Could not check your session.")
        }
        return (try? JSONDecoder().decode(Response.self, from: data))?.student
    }

    /// Ends a session on the server. Best effort: it never blocks signing out.
    static func endSession(_ token: String?) {
        struct Body: Encodable {
            let session_token: String
            let action = "logout"
        }
        guard let token else { return }
        Task { _ = try? await db.invoke("auth-session", Body(session_token: token)) }
    }

    /// What a manager can change on someone's profile. Only the fields that
    /// are set are sent.
    struct ProfileChanges: Encodable {
        var name: String?
        var role_id: Int?
        var is_active: Bool?
        var clear_password: Bool?
    }

    /// Manager-only profile changes. The server checks the session token.
    static func adminProfile(_ homebaseID: Int, _ changes: ProfileChanges, fallback: String) async throws {
        struct Body: Encodable {
            let session_token: String?
            let homebase_id: Int
            let name: String?
            let role_id: Int?
            let is_active: Bool?
            let clear_password: Bool?
        }
        struct ErrorBody: Decodable { let error: String? }
        let body = Body(
            session_token: Keychain.sessionToken, homebase_id: homebaseID,
            name: changes.name, role_id: changes.role_id,
            is_active: changes.is_active, clear_password: changes.clear_password
        )
        guard let response = try? await db.invoke("admin-profile", body) else {
            throw APIError(message: fallback)
        }
        guard (200..<300).contains(response.status) else {
            // Session and permission problems carry a message worth showing.
            let denied = response.status == 401 || response.status == 403
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: response.data))?.error
            throw APIError(message: denied ? message ?? fallback : fallback)
        }
    }

    static func setPassword(for student: Student, password: String) async throws {
        struct Body: Encodable {
            let homebase_id: String
            let password: String
            let name: String
            let session_token: String?
        }
        let (data, status) = try await db.invoke(
            "set-password",
            Body(
                homebase_id: String(student.homebaseID), password: password, name: student.name,
                session_token: Keychain.sessionToken
            )
        )
        try check(status, data, fallback: "Could not save password. Please try again.")
    }

    /// True when the profile still exists. Throws on network failure so the
    /// caller can tell "removed" apart from "offline".
    static func profileExists(_ homebaseID: Int) async throws -> Bool {
        let rows: [HomebaseIDRow] = try await db.select("profiles", [
            .select("homebase_id"), .eq("homebase_id", homebaseID), URLQueryItem(name: "limit", value: "1"),
        ])
        return !rows.isEmpty
    }

    // ── Student dashboard ─────────────────────────────────────────────────

    static func fetchDashboard(_ homebaseID: Int) async throws -> StudentDashboard {
        let me = URLQueryItem.eq("homebase_id", homebaseID)
        let byDate = URLQueryItem.order("date")

        // Not profiles_view: that leaves Test-role accounts out, and they still
        // need their own totals.
        async let profileRows: [ProfileRow] = db.select("student_totals_view", [
            .select("homebase_id,name,total_hrs,hrs_to_graduate,percent_complete"), me,
        ])
        async let hoursRows: [HoursRow] = db.select("hours", [.select("homebase_id,date,hours"), me, byDate])
        async let timeclockRows: [TimeclockHoursRow] = db.select("timeclock_entries", [
            .select("homebase_id,date,hours_worked"), me, byDate,
        ])
        async let deRows: [DeHoursRow] = db.select("de_hours", [
            .select("id,homebase_id,date,hours,module,percentage,verified"), me, byDate,
        ])
        async let gradeRows: [GradeRow] = db.select("grades", [
            .select("id,date,project,category,score,notes,grade_type"), me, .eq("is_active", "true"), byDate,
        ])

        do {
            guard let profile = try await profileRows.first else {
                throw APIError(message: "Failed to load dashboard")
            }
            return buildDashboard(
                profile: profile,
                hours: try await hoursRows,
                timeclock: try await timeclockRows,
                de: try await deRows,
                grades: try await gradeRows
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIError(message: "Failed to load dashboard data.")
        }
    }

    /// Pure assembly step, kept separate from the network calls.
    static func buildDashboard(
        profile: ProfileRow,
        hours: [HoursRow],
        timeclock: [TimeclockHoursRow],
        de: [DeHoursRow],
        grades: [GradeRow],
        now: Date = Date()
    ) -> StudentDashboard {
        // One in-person figure per day: a timeclock entry replaces a legacy
        // `hours` row for the same date.
        var byDate: [String: Double] = [:]
        for row in hours {
            guard let date = row.date else { continue }
            byDate[String(date.prefix(10))] = row.hours
        }
        for row in timeclock {
            guard let date = row.date else { continue }
            byDate[String(date.prefix(10))] = row.hoursWorked
        }
        let inPerson = byDate
            .map { HourEntry(date: $0.key, hours: $0.value) }
            .sorted { $0.date > $1.date }

        let deEntries = de
            .filter { $0.hours >= 0 && $0.date != nil }
            .map(\.entry)
            .sorted { $0.date > $1.date }

        let month = Format.localMonthKey(now)
        let monthHours = inPerson.filter { $0.date.hasPrefix(month) }.reduce(0) { $0 + $1.hours }
        let monthDe = deEntries.filter { $0.date.hasPrefix(month) }.reduce(0) { $0 + $1.hours }

        let gradeEntries = grades.map(\.entry)

        return StudentDashboard(
            totalHours: profile.totalHours,
            hoursToGraduate: profile.hoursToGraduate,
            percentComplete: profile.percentComplete,
            currentMonthHours: monthHours,
            currentMonthDeHours: monthDe,
            inPersonHours: inPerson,
            deHours: deEntries,
            examGrades: gradeEntries.filter { !$0.isWS },
            wsGrades: gradeEntries.filter { $0.isWS }
        )
    }

    // ── Timeclock PIN ─────────────────────────────────────────────────────

    static func studentHasPin(_ homebaseID: Int) async throws -> Bool {
        let rows: [HomebaseIDRow] = try await db.select("profiles", [
            .select("homebase_id"), .eq("homebase_id", homebaseID),
            URLQueryItem(name: "has_pin", value: "is.true"),
        ])
        return !rows.isEmpty
    }

    static func setPin(_ homebaseID: Int, pin: String) async throws {
        struct Body: Encodable {
            let homebase_id: Int
            let pin: String
            let session_token: String?
        }
        let (data, status) = try await db.invoke(
            "set-pin", Body(homebase_id: homebaseID, pin: pin, session_token: Keychain.sessionToken)
        )
        try check(status, data, fallback: "Failed to set PIN")
    }

    static func changePin(_ homebaseID: Int, current: String, new: String) async throws {
        struct Body: Encodable {
            let homebase_id: Int
            let current_pin: String
            let new_pin: String
            let session_token: String?
        }
        let (data, status) = try await db.invoke(
            "change-pin",
            Body(homebase_id: homebaseID, current_pin: current, new_pin: new, session_token: Keychain.sessionToken)
        )
        try check(status, data, fallback: "Failed to change PIN")
    }

    // ── Kiosk ─────────────────────────────────────────────────────────────

    /// Returns nil when the PIN is not recognised.
    static func studentByPin(_ pin: String) async throws -> TimeclockStudent? {
        struct Body: Encodable { let pin: String }
        struct Response: Decodable { let student: TimeclockStudent? }
        let (data, status) = try await db.invoke("verify-pin", Body(pin: pin))
        guard (200..<300).contains(status) else { return nil }
        return (try? JSONDecoder().decode(Response.self, from: data))?.student
    }

    static func activeSession(_ homebaseID: Int) async throws -> ActiveSession? {
        let rows: [OpenEntryRow] = try await db.select("timeclock_entries", [
            .select("id,clock_in,timeclock_breaks(id,break_start,break_end)"),
            .eq("homebase_id", homebaseID),
            URLQueryItem(name: "clock_out", value: "is.null"),
            .order("clock_in"),
            URLQueryItem(name: "limit", value: "1"),
        ])
        guard let entry = rows.first else { return nil }
        let openBreak = entry.breaks.first { $0.breakEnd == nil }
        return ActiveSession(
            id: entry.id,
            clockIn: Format.timestamp(entry.clockIn),
            activeBreak: openBreak.map { ActiveBreak(id: $0.id, breakStart: Format.timestamp($0.breakStart)) }
        )
    }

    /// Uploads a punch photo and returns its storage path, or nil if the
    /// upload failed. A missing photo never blocks a punch.
    static func uploadPunchPhoto(_ homebaseID: Int, jpeg: Data) async -> String? {
        let path = "\(homebaseID)/\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
        do {
            try await db.upload(bucket: Config.punchPhotosBucket, path: path, data: jpeg, contentType: "image/jpeg")
            return path
        } catch {
            return nil
        }
    }

    static func clockIn(_ homebaseID: Int, photoPath: String?) async throws {
        struct Body: Encodable {
            let homebase_id: Int
            let clock_in_photo_path: String?
        }
        try await db.insert("timeclock_entries", Body(homebase_id: homebaseID, clock_in_photo_path: photoPath))
    }

    static func clockOut(entryID: String, photoPath: String?) async throws {
        struct Body: Encodable {
            let clock_out: String
            let clock_out_photo_path: String?
        }
        try await db.update(
            "timeclock_entries", matching: [.eq("id", entryID)],
            Body(clock_out: Format.isoNow(), clock_out_photo_path: photoPath)
        )
    }

    static func startBreak(entryID: String, photoPath: String?) async throws {
        struct Body: Encodable {
            let entry_id: String
            let break_start_photo_path: String?
        }
        try await db.insert("timeclock_breaks", Body(entry_id: entryID, break_start_photo_path: photoPath))
    }

    static func endBreak(breakID: String, photoPath: String?) async throws {
        struct Body: Encodable {
            let break_end: String
            let break_end_photo_path: String?
        }
        try await db.update(
            "timeclock_breaks", matching: [.eq("id", breakID)],
            Body(break_end: Format.isoNow(), break_end_photo_path: photoPath)
        )
    }

    // ── Audit log ─────────────────────────────────────────────────────────

    enum AuditAction: String {
        case login, logout
        case pinReset = "pin_reset"
        case passwordClear = "password_clear"
        case timeclockReviewed = "timeclock_reviewed"
        case timeclockAdd = "timeclock_add"
        case timeclockEdit = "timeclock_edit"
        case deHoursEdit = "de_hours_edit"
        case deHoursRemove = "de_hours_remove"
        case gradeUpdate = "grade_update"
        case gradeRemove = "grade_remove"
        case viewAsStudent = "view_as_student"
        case roleChange = "role_change"
        case studentRemoved = "student_removed"
        case attentionResolved = "needs_attention_resolved"
        case attentionResolveAll = "needs_attention_resolve_all"
    }

    /// Records who did what. With no target given, the actor is the target
    /// (signing in, changing their own PIN). `targetRecord` names a row that
    /// is not a student, such as a needs-attention item. Best-effort: an audit failure
    /// never interrupts what the person is doing.
    static func audit(
        _ action: AuditAction,
        actor: Student,
        targetID: Int? = nil,
        targetName: String? = nil,
        targetRecord: String? = nil,
        description: String
    ) {
        struct Body: Encodable {
            let actor_id: Int
            let actor_name: String
            let action: String
            let target_id: String
            let target_name: String
            let description: String
        }
        let body = Body(
            actor_id: actor.homebaseID, actor_name: actor.name, action: action.rawValue,
            target_id: targetRecord ?? String(targetID ?? actor.homebaseID), target_name: targetName ?? actor.name,
            description: description
        )
        Task { try? await db.insert("audit_log", body) }
    }

    // ── Helpers ───────────────────────────────────────────────────────────

    private static func check(_ status: Int, _ data: Data, fallback: String) throws {
        struct ErrorBody: Decodable { let error: String? }
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
            throw APIError(message: message ?? fallback)
        }
    }
}
