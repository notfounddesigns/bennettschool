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

    func insert<Body: Encodable>(_ table: String, _ body: Body) async throws {
        var request = makeRequest(path: "rest/v1/\(table)", method: "POST", body: try JSONEncoder().encode(body))
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        let (_, status) = try await send(request)
        guard (200..<300).contains(status) else { throw APIError(message: "Request failed (\(status)).") }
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

    // ── Storage ───────────────────────────────────────────────────────────

    func upload(bucket: String, path: String, data: Data, contentType: String) async throws {
        var request = makeRequest(path: "storage/v1/object/\(bucket)/\(path)", method: "POST", body: data)
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue("false", forHTTPHeaderField: "x-upsert")
        let (_, status) = try await send(request)
        guard (200..<300).contains(status) else { throw APIError(message: "Upload failed (\(status)).") }
    }

    // ── Plumbing ──────────────────────────────────────────────────────────

    func makeRequest(path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil) -> URLRequest {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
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
