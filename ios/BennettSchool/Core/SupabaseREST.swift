import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// A minimal client for the three Supabase surfaces the app uses: PostgREST
/// tables, edge functions and storage uploads. It sends the same publishable
/// key as the web app; there is no per-user token yet.
struct SupabaseREST {
    static let shared: SupabaseREST = {
        var client = SupabaseREST(baseURL: Config.supabaseURL, key: Config.supabaseKey)
        #if DEBUG
        if let previewSession = PreviewData.session { client.session = previewSession }
        #endif
        return client
    }()

    let baseURL: URL
    let key: String
    var session: URLSession = .shared

    // ── Tables ────────────────────────────────────────────────────────────

    func select<Row: Decodable>(_ table: String, _ query: [URLQueryItem]) async throws -> [Row] {
        let request = makeRequest(path: "rest/v1/\(table)", query: query)
        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else { throw APIError(message: "Request failed (\(status)).") }
        return try JSONDecoder().decode([Row].self, from: data)
    }

    /// Reads every matching row. The server returns at most a page per
    /// request, so this keeps asking until a page comes back empty. The
    /// query needs an `order` that gives each row a fixed position.
    func selectAll<Row: Decodable>(_ table: String, _ query: [URLQueryItem]) async throws -> [Row] {
        var rows: [Row] = []
        while true {
            let page: [Row] = try await select(table, query + [
                URLQueryItem(name: "limit", value: "1000"),
                URLQueryItem(name: "offset", value: String(rows.count)),
            ])
            if page.isEmpty { return rows }
            rows += page
        }
    }

    func insert<Body: Encodable>(_ table: String, _ body: Body) async throws {
        var request = makeRequest(path: "rest/v1/\(table)", method: "POST", body: try JSONEncoder().encode(body))
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        let (_, status) = try await send(request)
        guard (200..<300).contains(status) else { throw APIError(message: "Request failed (\(status)).") }
    }

    /// Inserts one row and returns it, for when the new row's id is needed.
    func insertReturning<Body: Encodable, Row: Decodable>(_ table: String, _ body: Body) async throws -> Row {
        var request = makeRequest(path: "rest/v1/\(table)", method: "POST", body: try JSONEncoder().encode(body))
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        let (data, status) = try await send(request)
        guard (200..<300).contains(status),
              let row = try JSONDecoder().decode([Row].self, from: data).first else {
            throw APIError(message: "Request failed (\(status)).")
        }
        return row
    }

    func update<Body: Encodable>(_ table: String, matching query: [URLQueryItem], _ body: Body) async throws {
        var request = makeRequest(path: "rest/v1/\(table)", method: "PATCH", query: query, body: try JSONEncoder().encode(body))
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        let (_, status) = try await send(request)
        guard (200..<300).contains(status) else { throw APIError(message: "Request failed (\(status)).") }
    }

    // ── Edge functions ────────────────────────────────────────────────────

    func invoke<Body: Encodable>(_ function: String, _ body: Body) async throws -> (data: Data, status: Int) {
        let request = makeRequest(path: "functions/v1/\(function)", method: "POST", body: try JSONEncoder().encode(body))
        return try await send(request)
    }

    /// Calls an edge function that answers a GET with a file.
    func fetch(_ function: String, query: [URLQueryItem]) async throws -> (data: Data, status: Int) {
        var request = makeRequest(path: "functions/v1/\(function)", query: query)
        // Building a report takes longer than an ordinary query.
        request.timeoutInterval = 60
        return try await send(request)
    }

    // ── Storage ───────────────────────────────────────────────────────────

    func upload(bucket: String, path: String, data: Data, contentType: String) async throws {
        var request = makeRequest(path: "storage/v1/object/\(bucket)/\(path)", method: "POST", body: data)
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue("false", forHTTPHeaderField: "x-upsert")
        let (_, status) = try await send(request)
        guard (200..<300).contains(status) else { throw APIError(message: "Upload failed (\(status)).") }
    }

    /// Downloads a private file. Access follows the bucket's read policy,
    /// the same one the web app's signed links depend on.
    func download(bucket: String, path: String) async throws -> Data {
        let request = makeRequest(path: "storage/v1/object/authenticated/\(bucket)/\(path)")
        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else { throw APIError(message: "Download failed (\(status)).") }
        return data
    }

    // ── Plumbing ──────────────────────────────────────────────────────────

    func makeRequest(path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil) -> URLRequest {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query
            // A literal "+" in a query means a space to the server, which
            // would corrupt timestamps such as "…T13:58:00+00:00".
            components.percentEncodedQuery = components.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 20
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            // URLSession reports a cancelled task as URLError.cancelled.
            if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            throw APIError(message: "Network error. Please try again.")
        }
    }
}

extension URLQueryItem {
    static func eq(_ column: String, _ value: CustomStringConvertible) -> URLQueryItem {
        URLQueryItem(name: column, value: "eq.\(value)")
    }

    static func select(_ columns: String) -> URLQueryItem {
        URLQueryItem(name: "select", value: columns)
    }

    static func order(_ column: String, descending: Bool = true) -> URLQueryItem {
        URLQueryItem(name: "order", value: "\(column).\(descending ? "desc" : "asc")")
    }
}
