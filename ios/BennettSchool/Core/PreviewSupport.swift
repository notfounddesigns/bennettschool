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
    case login, setPassword, dashboard, hours, examGrades, wsGrades, changePin, manager
    case kioskLocked, kioskPin, kioskActions, kioskSuccess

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
        case _ where path.hasSuffix("/profiles_view"):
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
            return (200, #"[{"id":1,"date":"\#(day(2))","hours":2,"module":"Sanitation","percentage":96,"verified":true},{"id":2,"date":"\#(day(9))","hours":1.5,"module":"Hair Color Theory","percentage":88,"verified":true}]"#)
        case _ where path.hasSuffix("/grades"):
            return (200, #"[{"id":1,"date":"\#(day(3))","project":"Chapter 12 Exam","category":"Theory","score":94,"notes":null,"grade_type":"exam"},{"id":2,"date":"\#(day(10))","project":"Chapter 11 Exam","category":"Theory","score":83,"notes":"Retake available","grade_type":"exam"},{"id":3,"date":"\#(day(17))","project":"State Board Practice","category":"Practical","score":71,"notes":null,"grade_type":"exam"},{"id":4,"date":"\#(day(4))","project":"Roller Set","category":"Hair","score":92.5,"notes":null,"grade_type":"ws"},{"id":5,"date":"\#(day(11))","project":"Manicure","category":"Nails","score":78,"notes":"Watch cuticle work","grade_type":"ws"},{"id":6,"date":"\#(day(18))","project":"Basic Facial","category":"Skin","score":58,"notes":null,"grade_type":"ws"}]"#)
        default:
            return (200, "[]")
        }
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
