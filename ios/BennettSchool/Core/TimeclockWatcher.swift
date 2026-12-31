import Foundation

/// Listens for changes to shifts and breaks over Supabase Realtime, the same
/// feed the web portal's `subscribeToTimeclock` uses. The app has no Supabase
/// SDK, so this speaks the channel protocol directly over a web socket.
enum TimeclockWatcher {
    private static let topic = "realtime:timeclock-watch"
    private static let joinRef = "1"
    /// The server drops a connection that is silent for much longer.
    private static let heartbeatSeconds = 25.0
    private static let retrySeconds: [Double] = [1, 2, 5, 10]

    /// Runs until the surrounding task is cancelled, reconnecting as needed.
    /// `onChange` is called shortly after a shift or break changes, and once
    /// each time the connection is (re)established, to catch up on anything
    /// missed while it was down.
    static func run(onChange: @escaping @Sendable () async -> Void) async {
        var failures = 0
        while !Task.isCancelled {
            let joined = await listen(onChange: onChange)
            if Task.isCancelled { return }
            failures = joined ? 0 : failures + 1
            let delay = retrySeconds[min(failures, retrySeconds.count - 1)]
            try? await Task.sleep(for: .seconds(delay))
        }
    }

    private struct Frame: Decodable {
        struct Payload: Decodable { let status: String? }
        let event: String
        let ref: String?
        let payload: Payload?
    }

    private static var socketURL: URL? {
        var parts = URLComponents(
            url: Config.supabaseURL.appendingPathComponent("realtime/v1/websocket"), resolvingAgainstBaseURL: false
        )
        parts?.scheme = "wss"
        parts?.queryItems = [
            URLQueryItem(name: "apikey", value: Config.supabaseKey),
            URLQueryItem(name: "vsn", value: "1.0.0"),
        ]
        return parts?.url
    }

    private static func message(topic: String, event: String, ref: String, payload: [String: Any]) -> String {
        let object: [String: Any] = ["topic": topic, "event": event, "ref": ref, "join_ref": joinRef, "payload": payload]
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// One connection, from open to close. Returns whether the channel was
    /// joined, so the caller knows whether to back off.
    private static func listen(onChange: @escaping @Sendable () async -> Void) async -> Bool {
        guard let url = socketURL else { return false }
        let socket = URLSession.shared.webSocketTask(with: url)
        socket.resume()

        return await withTaskCancellationHandler { () async -> Bool in
            var joined = false
            var pending: Task<Void, Never>?
            // Several rows can change in one punch; wait for them to settle.
            func changed() {
                pending?.cancel()
                pending = Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    if !Task.isCancelled { await onChange() }
                }
            }

            let heartbeat = Task {
                var ref = 2
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(heartbeatSeconds))
                    if Task.isCancelled { return }
                    let beat = message(topic: "phoenix", event: "heartbeat", ref: String(ref), payload: [:])
                    ref += 1
                    do {
                        try await socket.send(.string(beat))
                    } catch {
                        // Ends the receive loop below, which reconnects.
                        socket.cancel(with: .goingAway, reason: nil)
                        return
                    }
                }
            }
            defer {
                heartbeat.cancel()
                socket.cancel(with: .goingAway, reason: nil)
            }

            let tables = ["timeclock_entries", "timeclock_breaks"].map {
                ["event": "*", "schema": "public", "table": $0]
            }
            let join = message(
                topic: topic, event: "phx_join", ref: joinRef,
                payload: ["config": ["postgres_changes": tables]]
            )

            do {
                try await socket.send(.string(join))
                while !Task.isCancelled {
                    guard case .string(let text) = try await socket.receive(),
                          let frame = try? JSONDecoder().decode(Frame.self, from: Data(text.utf8)) else { continue }
                    switch frame.event {
                    case "phx_reply" where frame.ref == joinRef:
                        guard frame.payload?.status == "ok" else { return joined }
                        joined = true
                        changed()
                    case "postgres_changes":
                        changed()
                    case "phx_error", "phx_close":
                        return joined
                    default:
                        break
                    }
                }
            } catch {
                // The socket closed or the network dropped; the caller retries.
            }
            return joined
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }
}
