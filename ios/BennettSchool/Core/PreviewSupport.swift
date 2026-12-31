#if DEBUG
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Debug-only screenshot mode. Launching with `-uiPreview <screen>` shows one
/// screen filled with made-up sample data and answers every network request
/// locally, so CI can capture screenshots without touching the live backend.
/// None of this is compiled into release builds.
enum PreviewScreen: String, CaseIterable {
    case login, loginBiometric, setPassword, dashboard, hours, examGrades, wsGrades, changePin
    case manager, managerStudent, managerReview, managerActivity
    case managerAddEntry, managerEditShift, managerPhotos, managerAddStudent, managerEditStudent, managerExport, managerAttention
    case kioskLocked, kioskPin, kioskActions, kioskSuccess, kioskLockPrompt

    static let current: PreviewScreen? =
        UserDefaults.standard.string(forKey: "uiPreview").flatMap(PreviewScreen.init(rawValue:))
}

enum PreviewData {
    static let student = Student(homebaseID: 101, name: "jordan avery", roleID: 1)
    static let manager = Student(homebaseID: 7, name: "morgan ellis", roleID: Config.managerRoleID)

    /// A URLSession that never leaves the device, or nil outside screenshot mode.
    static var session: URLSession? {
        guard PreviewScreen.current != nil else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PreviewURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    static func response(for request: URLRequest) -> (status: Int, body: String) {
        let path = request.url?.path ?? ""
        let query = request.url?.query ?? ""
        if request.httpMethod != "GET" && !path.contains("/functions/") {
            return (201, "")
        }

        switch path {
        case _ where path.hasSuffix("/functions/v1/verify-pin"):
            return (200, #"{"student":{"homebase_id":101,"name":"jordan avery"}}"#)
        case _ where path.contains("/functions/"):
            return (200, "{}")
        case _ where path.hasSuffix("/profiles_view") && query.contains("role_name"):
            return (200, roster)
        case _ where path.hasSuffix("/profiles_view") && query.contains("homebase_id=in."):
            return (200, #"[{"homebase_id":101,"name":"jordan avery"},{"homebase_id":104,"name":"riley chen"}]"#)
        case _ where path.hasSuffix("/needs_attention_items"):
            return (200, "[" + [
                ("n1", 103, "devon price", 1, "no_clock_in"), ("n2", 105, "sam okafor", 1, "no_clock_in"),
                ("n3", 107, "avery martinez", 1, "no_timepunch_image"), ("n4", 104, "riley chen", 2, "no_clock_out"),
                ("n5", 105, "sam okafor", 2, "no_clock_in"), ("n6", 102, "casey nguyen", 3, "no_timepunch_image"),
            ].map {
                #"{"id":"\#($0.0)","homebase_id":\#($0.1),"student_name":"\#($0.2)","date":"\#(day($0.3))","type":"\#($0.4)","description":null}"#
            }.joined(separator: ",") + "]")
        case _ where path.hasSuffix("/roles"):
            return (200, #"[{"id":1,"role_name":"Student"},{"id":2,"role_name":"CIT"},{"id":3,"role_name":"Admin"}]"#)
        case _ where path.hasSuffix("/timeclock_status"):
            return (200, shifts)
        case _ where path.hasSuffix("/timeclock_breaks"):
            return (200, #"[{"entry_id":"r2"}]"#)
        case _ where path.hasSuffix("/timeclock_entries") && query.contains("clock_in_photo_path"):
            return (200, #"[{"id":"e9","clock_in":"\#(day(1))T13:58:00+00:00","clock_out":"\#(day(1))T22:00:00+00:00","clock_in_photo_path":"101/1.jpg","clock_out_photo_path":"101/4.jpg","timeclock_breaks":[{"id":"b9","break_start":"\#(day(1))T17:00:00+00:00","break_end":"\#(day(1))T17:30:00+00:00","break_start_photo_path":"101/2.jpg","break_end_photo_path":"101/3.jpg"}]}]"#)
        case _ where path.hasSuffix("/timeclock_entries") && query.contains("auto_closed"):
            return (200, query.contains("id=in.")
                ? #"[{"id":"r2","homebase_id":104,"date":"\#(day(2))","clock_in":"\#(day(2))T14:02:00+00:00","clock_out":"\#(day(2))T22:10:00+00:00","hours_worked":7.5,"auto_closed":false,"timeclock_breaks":[{"id":"b2","break_start":"\#(day(2))T17:30:00+00:00","break_end":"\#(day(2))T18:00:00+00:00","auto_closed":true}]}]"#
                : #"[{"id":"r1","homebase_id":101,"date":"\#(day(1))","clock_in":"\#(day(1))T13:55:00+00:00","clock_out":"\#(day(1))T23:00:00+00:00","hours_worked":9.08,"auto_closed":true,"timeclock_breaks":[]}]"#)
        case _ where path.hasSuffix("/audit_log"):
            return (200, #"[{"id":"a1","actor_name":"morgan ellis","action":"timeclock_reviewed","target_name":"riley chen","description":"Marked an auto-fixed timesheet reviewed for Riley Chen (\#(day(3)))","created_at":"\#(day(0))T15:12:00+00:00"},{"id":"a2","actor_name":"morgan ellis","action":"pin_reset","target_name":"sam okafor","description":"Set PIN for Sam Okafor","created_at":"\#(day(0))T14:40:00+00:00"},{"id":"a3","actor_name":"jordan avery","action":"login","target_name":"jordan avery","description":"jordan avery signed in","created_at":"\#(day(0))T13:58:00+00:00"},{"id":"a4","actor_name":"morgan ellis","action":"grade_update","target_name":"taylor brooks","description":"Edited an exam grade entry (Chapter 12 Exam / Theory)","created_at":"\#(day(1))T20:05:00+00:00"},{"id":"a5","actor_name":"morgan ellis","action":"view_as_student","target_name":"jordan avery","description":"morgan ellis viewed jordan avery's dashboard","created_at":"\#(day(1))T18:31:00+00:00"}]"#)
        case _ where path.hasSuffix("/student_totals_view"):
            return (200, #"[{"homebase_id":101,"name":"jordan avery","total_hrs":1012.5,"hrs_to_graduate":487.5,"percent_complete":67.5}]"#)
        case _ where path.hasSuffix("/profiles"):
            return (200, #"[{"homebase_id":101}]"#)
        case _ where path.hasSuffix("/hours"):
            return (200, "[" + [(6, 7.5), (7, 8.0), (8, 6.25)]
                .map { #"{"date":"\#(day($0.0))T00:00:00+00:00","hours":\#($0.1)}"# }
                .joined(separator: ",") + "]")
        case _ where path.hasSuffix("/timeclock_entries") && query.contains("clock_out=is.null"):
            return (200, #"[{"id":"e1","clock_in":"\#(day(0))T13:58:00+00:00","timeclock_breaks":[]}]"#)
        case _ where path.hasSuffix("/timeclock_entries"):
            return (200, "[" + [(1, 7.75), (2, 8.0), (3, 7.5), (4, 8.25), (5, 6.0)]
                .map { #"{"date":"\#(day($0.0))","hours_worked":\#($0.1)}"# }
                .joined(separator: ",") + "]")
        case _ where path.hasSuffix("/de_hours"):
            return (200, #"[{"id":1,"date":"\#(day(2))","hours":2,"module":"Sanitation","percentage":96,"verified":true},{"id":2,"homebase_id":101,"date":"\#(day(9))","hours":1.5,"module":"Hair Color Theory","percentage":88,"verified":true}]"#)
        case _ where path.hasSuffix("/grades"):
            return (200, #"[{"id":"0d6f2c1e-0000-4000-8000-000000000001","homebase_id":101,"date":"\#(day(3))","project":"Chapter 12 Exam","category":"Theory","score":94,"notes":null,"grade_type":"exam"},{"id":"0d6f2c1e-0000-4000-8000-000000000002","homebase_id":101,"date":"\#(day(10))","project":"Chapter 11 Exam","category":"Theory","score":83,"notes":"Retake available","grade_type":"exam"},{"id":"0d6f2c1e-0000-4000-8000-000000000003","homebase_id":101,"date":"\#(day(17))","project":"State Board Practice","category":"Practical","score":71,"notes":null,"grade_type":"exam"},{"id":"0d6f2c1e-0000-4000-8000-000000000004","homebase_id":101,"date":"\#(day(4))","project":"Roller Set","category":"Hair","score":92.5,"notes":null,"grade_type":"ws"},{"id":"0d6f2c1e-0000-4000-8000-000000000005","homebase_id":101,"date":"\#(day(11))","project":"Manicure","category":"Nails","score":78,"notes":"Watch cuticle work","grade_type":"ws"},{"id":"0d6f2c1e-0000-4000-8000-000000000006","homebase_id":101,"date":"\#(day(18))","project":"Basic Facial","category":"Skin","score":58,"notes":null,"grade_type":"ws"}]"#)
        default:
            return (200, "[]")
        }
    }

    private static let roster = "[" + [
        (101, "jordan avery", "Student", 1012.5, 487.5, 67.5),
        (102, "casey nguyen", "Student", 1466.0, 34.0, 97.7),
        (103, "devon price", "Student", 388.25, 1111.75, 25.9),
        (104, "riley chen", "Student", 745.0, 755.0, 49.7),
        (105, "sam okafor", "Student", 120.5, 1379.5, 8.0),
        (106, "taylor brooks", "Student", 1230.75, 269.25, 82.1),
        (107, "avery martinez", "Student", 905.0, 595.0, 60.3),
    ].map {
        #"{"homebase_id":\#($0.0),"name":"\#($0.1)","role_id":1,"role_name":"\#($0.2)","total_hrs":\#($0.3),"hrs_to_graduate":\#($0.4),"percent_complete":\#($0.5)}"#
    }.joined(separator: ",") + "]"

    private static var shifts: String {
        func shift(_ id: Int, _ name: String, _ daysAgo: Int, out: String?, clockedIn: Bool, onBreak: Bool, hours: Double) -> String {
            let d = day(daysAgo)
            let clockOut = out.map { #""\#(d)T\#($0):00+00:00""# } ?? "null"
            let breakEnd = onBreak ? "null" : #""\#(d)T17:30:00+00:00""#
            return #"{"homebase_id":\#(id),"name":"\#(name)","date":"\#(d)","clock_in":"\#(d)T13:58:00+00:00","clock_out":\#(clockOut),"is_clocked_in":\#(clockedIn),"on_break":\#(onBreak),"break_start":"\#(d)T17:00:00+00:00","break_end":\#(breakEnd),"worked_hours":\#(hours)}"#
        }
        var rows = [
            shift(101, "jordan avery", 0, out: nil, clockedIn: true, onBreak: false, hours: 2.25),
            shift(104, "riley chen", 0, out: nil, clockedIn: true, onBreak: true, hours: 3.0),
            shift(106, "taylor brooks", 0, out: nil, clockedIn: true, onBreak: false, hours: 2.25),
            shift(102, "casey nguyen", 0, out: "21:30", clockedIn: false, onBreak: false, hours: 7.0),
        ]
        for daysAgo in 1...5 {
            rows.append(shift(101, "jordan avery", daysAgo, out: "22:00", clockedIn: false, onBreak: false, hours: [7.75, 8.0, 7.5, 8.25, 6.0][daysAgo - 1]))
        }
        rows.append(shift(107, "avery martinez", 1, out: "21:45", clockedIn: false, onBreak: false, hours: 7.25))
        return "[" + rows.joined(separator: ",") + "]"
    }

    /// The calendar date `daysAgo` days back, as yyyy-MM-dd.
    private static func day(_ daysAgo: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

final class PreviewURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (status, body) = PreviewData.response(for: request)
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
#endif
