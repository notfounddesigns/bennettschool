import Foundation

// Pure helpers behind the roster filters, sorting, absence flags, month
// sections and the graduation projection. No networking and no UI.

// ── Roster filter and sort ────────────────────────────────────────────────

/// The four headcount tiles above the roster; each doubles as a filter.
enum RosterBucket: String, CaseIterable, Identifiable {
    case clockedIn, onBreak, clockedOut, notInToday

    var id: String { rawValue }

    var label: String {
        switch self {
        case .clockedIn: return "Clocked in"
        case .onBreak: return "On break"
        case .clockedOut: return "Clocked out"
        case .notInToday: return "Not in today"
        }
    }
}

enum RosterSort: String, CaseIterable, Identifiable {
    case status, name, closestToGraduating, mostHoursLeft

    var id: String { rawValue }

    var label: String {
        switch self {
        case .status: return "Clocked In First"
        case .name: return "Name"
        case .closestToGraduating: return "Closest to Graduating"
        case .mostHoursLeft: return "Most Hours Left"
        }
    }
}

extension StudentGroup {
    var bucket: RosterBucket {
        guard let today = todayEntry else { return .notInToday }
        if today.onBreak { return .onBreak }
        return today.isClockedIn ? .clockedIn : .clockedOut
    }

    var isManager: Bool { roleID == Config.managerRoleID }
    var hasGraduated: Bool { hoursToGraduate <= 0 }

    /// The calendar date (yyyy-MM-dd) of the most recent shift on record.
    var lastShiftDay: String? {
        allEntries.map(\.date).max()
    }
}

extension Roster {
    /// A student is flagged after this many days without a shift.
    static let absenceThresholdDays = 7

    static func apply(
        _ groups: [StudentGroup], search: String, bucket: RosterBucket?, sort: RosterSort
    ) -> [StudentGroup] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = groups.filter { group in
            (bucket == nil || group.bucket == bucket)
                && (query.isEmpty || group.name.lowercased().contains(query))
        }
        let byName: (StudentGroup, StudentGroup) -> Bool = { $0.name.lowercased() < $1.name.lowercased() }
        switch sort {
        case .status:
            // `groups` already arrives clocked-in first, then by name.
            return filtered
        case .name:
            return filtered.sorted(by: byName)
        case .closestToGraduating:
            // Students who have already finished go to the end.
            return filtered.sorted { a, b in
                if a.hasGraduated != b.hasGraduated { return !a.hasGraduated }
                if a.hoursToGraduate != b.hoursToGraduate { return a.hoursToGraduate < b.hoursToGraduate }
                return byName(a, b)
            }
        case .mostHoursLeft:
            return filtered.sorted { a, b in
                if a.hoursToGraduate != b.hoursToGraduate { return a.hoursToGraduate > b.hoursToGraduate }
                return byName(a, b)
            }
        }
    }

    /// Whole days between two yyyy-MM-dd dates, or nil if either is malformed.
    static func days(from start: String, to end: String) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
        func date(_ raw: String) -> Date? {
            let parts = raw.prefix(10).split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }
        guard let a = date(start), let b = date(end) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }

    /// A short warning for a student who has not been in lately, or nil.
    /// Managers and students who have finished their hours are never flagged.
    static func absenceFlag(for group: StudentGroup, today: String = Roster.localDay()) -> String? {
        guard !group.isManager, !group.hasGraduated else { return nil }
        guard let last = group.lastShiftDay else { return "No recent shifts" }
        guard let gap = days(from: last, to: today), gap >= absenceThresholdDays else { return nil }
        return "Absent \(gap) days"
    }
}

// ── Month and day sections ────────────────────────────────────────────────

struct RecordSection<Item>: Identifiable {
    let id: String        // "yyyy-MM" or "yyyy-MM-dd"
    let title: String
    let items: [Item]
    let totalHours: Double
}

enum Sections {
    /// Groups rows that are already in display order into month sections,
    /// keeping that order and adding up each month's hours.
    static func byMonth<Item>(
        _ items: [Item], date: (Item) -> String, hours: (Item) -> Double
    ) -> [RecordSection<Item>] {
        group(items, key: { String(date($0).prefix(7)) }, title: Format.monthTitle, hours: hours)
    }

    /// Groups rows into calendar days in the device's time zone.
    static func byDay<Item>(
        _ items: [Item], date: (Item) -> Date?, today: String = Roster.localDay()
    ) -> [RecordSection<Item>] {
        group(
            items,
            key: { date($0).map { Roster.localDay($0) } ?? "" },
            title: { Format.dayTitle($0, today: today) },
            hours: { _ in 0 }
        )
    }

    /// Groups rows by a yyyy-MM-dd date they already carry.
    static func byDate<Item>(
        _ items: [Item], date: (Item) -> String, today: String = Roster.localDay()
    ) -> [RecordSection<Item>] {
        group(
            items,
            key: { String(date($0).prefix(10)) },
            title: { Format.dayTitle($0, today: today) },
            hours: { _ in 0 }
        )
    }

    private static func group<Item>(
        _ items: [Item], key: (Item) -> String, title: (String) -> String, hours: (Item) -> Double
    ) -> [RecordSection<Item>] {
        var order: [String] = []
        var buckets: [String: [Item]] = [:]
        for item in items {
            let k = key(item)
            if buckets[k] == nil { order.append(k) }
            buckets[k, default: []].append(item)
        }
        return order.map { k in
            let rows = buckets[k] ?? []
            return RecordSection(id: k, title: title(k), items: rows, totalHours: rows.reduce(0) { $0 + hours($1) })
        }
    }
}

extension Format {
    private static let monthNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]

    /// "2026-12" → "December 2026".
    static func monthTitle(_ key: String) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count >= 2, (1...12).contains(parts[1]) else { return key.isEmpty ? "Undated" : key }
        return "\(monthNames[parts[1] - 1]) \(parts[0])"
    }

    /// "Today", "Yesterday", or a date such as "Dec 17, 2026".
    static func dayTitle(_ key: String, today: String) -> String {
        guard !key.isEmpty else { return "Undated" }
        switch Roster.days(from: key, to: today) {
        case 0: return "Today"
        case 1: return "Yesterday"
        default: return simpleDate(key)
        }
    }

    static func monthYear(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return monthTitle(String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0))
    }
}

// ── Graduation projection ─────────────────────────────────────────────────

struct GraduationProjection: Equatable {
    let weeklyHours: Double
    let date: Date
}

enum Pace {
    static let windowDays = 28

    /// Projects a finish date from the hours logged over the last four weeks.
    /// Returns nil when the student has finished or logged nothing recently.
    static func projection(
        rows: [CombinedHourRow], hoursRemaining: Double, now: Date = Date()
    ) -> GraduationProjection? {
        guard hoursRemaining > 0 else { return nil }
        let today = Roster.localDay(now)
        let recent = rows.reduce(0.0) { sum, row in
            guard let age = Roster.days(from: row.date, to: today), (0..<windowDays).contains(age) else { return sum }
            return sum + row.hours
        }
        let weekly = recent / (Double(windowDays) / 7)
        guard weekly > 0 else { return nil }
        let days = (hoursRemaining / weekly * 7).rounded(.up)
        guard days < 365 * 10, let date = Calendar.current.date(byAdding: .day, value: Int(days), to: now) else { return nil }
        return GraduationProjection(weeklyHours: weekly, date: date)
    }

    static func average(_ grades: [GradeEntry]) -> Double? {
        grades.isEmpty ? nil : grades.reduce(0) { $0 + $1.score } / Double(grades.count)
    }
}
