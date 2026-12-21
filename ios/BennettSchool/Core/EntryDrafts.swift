import Foundation

/// A shift as typed into the entry editor: a day plus clock times, with an
/// optional break. Turning it into timestamps applies the same rules as the
/// web app's Add Entry dialog.
struct PunchDraft: Equatable {
    struct Times: Equatable {
        let clockIn: Date
        let clockOut: Date
        let breakStart: Date?
        let breakEnd: Date?

        var workedHours: Double {
            var seconds = clockOut.timeIntervalSince(clockIn)
            if let breakStart, let breakEnd { seconds -= breakEnd.timeIntervalSince(breakStart) }
            return max(seconds, 0) / 3600
        }
    }

    var day: Date
    var clockIn: Date
    var clockOut: Date
    var hasBreak = false
    var breakStart: Date
    var breakEnd: Date

    /// A blank shift for `day`: 9 to 5 with a half-hour break ready to switch on.
    init(day: Date = Date(), calendar: Calendar = .current) {
        self.day = day
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        clockIn = at(9, 0)
        clockOut = at(17, 0)
        breakStart = at(12, 0)
        breakEnd = at(12, 30)
    }

    /// The typed times placed on `day`, or an error naming what is wrong.
    func resolved(calendar: Calendar = .current) throws -> Times {
        func onDay(_ time: Date) -> Date {
            let parts = calendar.dateComponents([.hour, .minute], from: time)
            return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? time
        }
        let start = onDay(clockIn)
        let end = onDay(clockOut)
        guard end > start else { throw APIError(message: "Clock Out must be after Clock In.") }
        guard hasBreak else {
            return Times(clockIn: start, clockOut: end, breakStart: nil, breakEnd: nil)
        }
        let pauseStart = onDay(breakStart)
        let pauseEnd = onDay(breakEnd)
        guard pauseEnd > pauseStart else { throw APIError(message: "Break End must be after Break Start.") }
        guard pauseStart >= start, pauseEnd <= end else {
            throw APIError(message: "Break must fall within Clock In and Clock Out.")
        }
        return Times(clockIn: start, clockOut: end, breakStart: pauseStart, breakEnd: pauseEnd)
    }

    var workedHours: Double? {
        try? resolved().workedHours
    }
}

/// Parsing for the editor's number fields.
enum EntryInput {
    /// A number of zero or more, or nil when the text is not one.
    static func amount(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(trimmed), value.isFinite, value >= 0 else { return nil }
        return value
    }

    /// An optional 0–100 value. Blank is allowed and returns `.some(nil)`;
    /// anything unreadable or out of range returns nil.
    static func percentage(_ text: String) -> Double?? {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return .some(nil) }
        guard let value = amount(text), value <= 100 else { return nil }
        return .some(value)
    }

    /// Text for a number field, without a trailing ".0".
    static func text(_ value: Double?) -> String {
        value.map(Format.plainNumber) ?? ""
    }
}

extension Format {
    /// A local calendar day from "yyyy-MM-dd", at noon so it never slips a
    /// day when the device changes time zone.
    static func day(_ raw: String, calendar: Calendar = .current) -> Date? {
        let parts = raw.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    static func isoString(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }
}
