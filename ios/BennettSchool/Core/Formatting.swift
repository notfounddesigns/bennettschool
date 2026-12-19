import Foundation

enum Format {
    /// Hour values are always shown with fixed precision (2 unless stated).
    static func hours(_ value: Double, precision: Int = 2) -> String {
        String(format: "%.\(precision)f", value)
    }

    static func scoreToLetter(_ score: Double) -> String {
        if score >= 90 { return "A" }
        if score >= 80 { return "B" }
        if score >= 70 { return "C" }
        if score >= 60 { return "D" }
        return "F"
    }

    /// Trims a number for display without a trailing ".0" (e.g. 92 or 92.5).
    static func plainNumber(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    /// "2026-07-04…" → "Jul 4, 2026". Reads only the calendar date so the
    /// result never shifts with the device time zone.
    static func simpleDate(_ raw: String) -> String {
        let parts = raw.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return raw }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(months[parts[1] - 1]) \(parts[2]), \(parts[0])"
    }

    /// The device's current month as "yyyy-MM", for "This Month" totals.
    static func localMonthKey(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    static func initials(_ name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        return letters.isEmpty ? "??" : letters.joined()
    }

    /// Uppercases the first letter of each word and leaves the rest alone,
    /// so "o'neal" becomes "O'Neal" the same way the web app shows it.
    static func titleCase(_ text: String) -> String {
        var result = ""
        var previousIsWord = false
        for ch in text {
            let isWord = ch.isLetter || ch.isNumber || ch == "_"
            result += (isWord && !previousIsWord) ? String(ch).uppercased() : String(ch)
            previousIsWord = isWord
        }
        return result
    }

    /// Parses a Postgres timestamptz such as "2026-07-04T13:05:11.123456+00:00".
    static func timestamp(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        var text = raw.replacingOccurrences(of: " ", with: "T")
        if let dot = text.firstIndex(of: ".") {
            let afterDot = text[text.index(after: dot)...]
            let end = afterDot.firstIndex { !$0.isNumber } ?? text.endIndex
            text.removeSubrange(dot..<end)
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    static func isoNow() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }

    /// "Dec 19, 4:15 PM" for activity log entries.
    static func dateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMM d, h:mm a"
        return formatter.string(from: date)
    }

    static func longDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "EEEE, MMMM d"
        return formatter.string(from: date)
    }

    /// Splits "First Last" the way sign-in expects, normalising the curly
    /// apostrophes the iOS keyboard inserts so names like O'Neal match.
    static func splitName(_ input: String) -> (first: String, last: String)? {
        let cleaned = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{2019}", with: "'")
        let parts = cleaned.split(separator: " ").map(String.init)
        guard parts.count >= 2 else { return nil }
        return (parts[0], parts[1])
    }
}
