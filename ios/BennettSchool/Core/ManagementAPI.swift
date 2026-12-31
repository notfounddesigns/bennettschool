import Foundation

/// Backend calls used only by the management dashboard. As with `API.swift`,
/// each mirrors a function in the web app's `src/lib/api.ts`.
extension API {
    static func fetchEmployees() async throws -> [MgmtEmployee] {
        try await db.select("profiles_view", [
            .select("homebase_id,name,role_id,role_name,total_hrs,hrs_to_graduate,percent_complete"),
            .order("name", descending: false),
        ])
    }

    static func fetchTimeclockStatus() async throws -> [TimeclockStatusEntry] {
        try await db.select("timeclock_status", [
            .select("homebase_id,name,date,clock_in,clock_out,is_clocked_in,on_break,break_start,break_end,worked_hours"),
            .order("clock_in"),
        ])
    }

    /// Every active grade, keyed by student.
    static func fetchAllGrades() async throws -> [Int: [GradeEntry]] {
        let rows: [GradeRow] = try await db.select("grades", [
            .select("id,homebase_id,date,project,category,score,notes,grade_type"),
            .eq("is_active", "true"),
            .order("date"),
        ])
        var result: [Int: [GradeEntry]] = [:]
        for row in rows {
            guard let student = row.homebaseID else { continue }
            result[student, default: []].append(row.entry)
        }
        return result
    }

    static func fetchDeHours(_ homebaseID: Int) async throws -> [DeEntry] {
        let rows: [DeHoursRow] = try await db.select("de_hours", [
            .select("id,date,hours,module,percentage,verified"),
            .eq("homebase_id", homebaseID),
            .eq("is_active", "true"),
            .order("date"),
        ])
        return rows.map(\.entry)
    }

    /// Timesheets where the shift, or one of its breaks, was closed
    /// automatically overnight.
    static func fetchNeedsReview() async throws -> [NeedsReviewEntry] {
        let columns = "id,homebase_id,date,clock_in,clock_out,hours_worked,auto_closed,timeclock_breaks(id,break_start,break_end,auto_closed)"

        let flaggedBreaks: [EntryIDRow] = try await db.select("timeclock_breaks", [
            .select("entry_id"), .eq("auto_closed", "true"),
        ])
        let breakEntryIDs = Array(Set(flaggedBreaks.map(\.entryID))).sorted()

        async let autoClosed: [NeedsReviewRow] = db.select("timeclock_entries", [
            .select(columns), .eq("auto_closed", "true"),
        ])
        var breakParents: [NeedsReviewRow] = []
        if !breakEntryIDs.isEmpty {
            breakParents = try await db.select("timeclock_entries", [
                .select(columns), .isIn("id", breakEntryIDs),
            ])
        }

        // An entry flagged on both counts comes back twice; keep one.
        var rows: [String: NeedsReviewRow] = [:]
        for row in try await autoClosed + breakParents { rows[row.id] = row }
        guard !rows.isEmpty else { return [] }

        let studentIDs = Array(Set(rows.values.map(\.homebaseID))).sorted()
        let profiles: [ProfileNameRow] = (try? await db.select("profiles_view", [
            .select("homebase_id,name"), .isIn("homebase_id", studentIDs),
        ])) ?? []
        let names = Dictionary(profiles.map { ($0.homebaseID, $0.name ?? "") }, uniquingKeysWith: { first, _ in first })

        return assembleNeedsReview(rows: Array(rows.values), names: names)
    }

    static func assembleNeedsReview(rows: [NeedsReviewRow], names: [Int: String]) -> [NeedsReviewEntry] {
        rows
            .map { row in
                let name = names[row.homebaseID].flatMap { $0.isEmpty ? nil : $0 } ?? "Student \(row.homebaseID)"
                return NeedsReviewEntry(
                    id: row.id, homebaseID: row.homebaseID, studentName: name,
                    date: row.date, clockIn: row.clockIn, clockOut: row.clockOut,
                    hoursWorked: row.hoursWorked, autoClosed: row.autoClosed,
                    breaks: row.breaks.sorted { $0.breakStart < $1.breakStart }
                )
            }
            .sorted { a, b in
                if a.date != b.date { return a.date > b.date }
                return a.studentName.lowercased() < b.studentName.lowercased()
            }
    }

    /// Clears the auto-closed flags only; the recorded times are untouched.
    static func markReviewed(entryID: String) async throws {
        struct Body: Encodable { let auto_closed = false }
        do {
            try await db.update("timeclock_entries", matching: [.eq("id", entryID)], Body())
            try await db.update(
                "timeclock_breaks", matching: [.eq("entry_id", entryID), .eq("auto_closed", "true")], Body()
            )
        } catch {
            throw APIError(message: "Failed to mark this timesheet reviewed")
        }
    }

    // ── Needs attention ───────────────────────────────────────────────────

    /// The most open items one request loads. There can be thousands.
    static let attentionPageSize = 200

    private static func openAttention(_ type: AttentionType?) -> [URLQueryItem] {
        var query: [URLQueryItem] = [.eq("is_resolved", "false")]
        if let type { query.append(.eq("type", type.rawValue)) }
        return query
    }

    /// The newest open items, optionally of one type.
    static func fetchAttention(type: AttentionType?) async throws -> [AttentionItem] {
        do {
            return try await db.select("needs_attention_items", openAttention(type) + [
                .select("id,homebase_id,student_name,date,type,description"),
                URLQueryItem(name: "order", value: "date.desc,student_name.asc,id.asc"),
                URLQueryItem(name: "limit", value: String(attentionPageSize)),
            ])
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIError(message: "Failed to load needs attention items")
        }
    }

    /// How many open items there are of each type.
    static func countAttention() async throws -> [AttentionType: Int] {
        try await withThrowingTaskGroup(of: (AttentionType, Int).self) { group in
            for type in AttentionType.allCases {
                group.addTask {
                    (type, try await db.count("needs_attention_items", openAttention(type) + [.select("id")]))
                }
            }
            var counts: [AttentionType: Int] = [:]
            for try await (type, count) in group { counts[type] = count }
            return counts
        }
    }

    private struct ResolveAttention: Encodable {
        let is_resolved = true
        let resolved_at = Format.isoNow()
    }

    static func resolveAttention(id: String) async throws {
        do {
            try await db.update("needs_attention_items", matching: [.eq("id", id)], ResolveAttention())
        } catch {
            throw APIError(message: "Failed to resolve item")
        }
    }

    /// Resolves every open item, or every open item of one type, in one
    /// request, including those not loaded on screen.
    static func resolveAllAttention(type: AttentionType?) async throws {
        do {
            try await db.update("needs_attention_items", matching: openAttention(type), ResolveAttention())
        } catch {
            throw APIError(message: "Failed to resolve items")
        }
    }

    /// The month's attendance workbook (.xlsx), built by the same edge
    /// function the web portal downloads from.
    static func exportAttendance(month: Int, year: Int) async throws -> Data {
        let failure = APIError(message: "Export failed. Please try again.")
        let result: (data: Data, status: Int)
        do {
            result = try await db.fetch("export-hours", query: [
                URLQueryItem(name: "month", value: String(month)),
                URLQueryItem(name: "year", value: String(year)),
            ])
        } catch {
            throw failure
        }
        // Every .xlsx file is a zip archive, which starts with "PK".
        guard (200..<300).contains(result.status), result.data.starts(with: [0x50, 0x4B]) else { throw failure }
        return result.data
    }

    static func fetchAuditLog(limit: Int = 200) async throws -> [AuditLogRecord] {
        try await db.select("audit_log", [
            .select("id,actor_id,actor_name,action,target_id,target_name,description,created_at"),
            .order("created_at"),
            URLQueryItem(name: "limit", value: String(limit)),
        ])
    }

    /// Clears the password so the student creates a new one at next sign-in.
    static func clearPassword(_ homebaseID: Int) async throws {
        struct Body: Encodable {
            enum CodingKeys: String, CodingKey { case password_hash }
            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encodeNil(forKey: .password_hash)
            }
        }
        do {
            try await db.update("profiles", matching: [.eq("homebase_id", homebaseID)], Body())
        } catch {
            throw APIError(message: "Failed to reset password. Please try again.")
        }
    }
}

extension URLQueryItem {
    static func isIn(_ column: String, _ values: [CustomStringConvertible]) -> URLQueryItem {
        URLQueryItem(name: column, value: "in.(\(values.map(\.description).joined(separator: ",")))")
    }
}
