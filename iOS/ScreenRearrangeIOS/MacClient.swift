import Network
import Foundation

// HTTP client that speaks directly to the Mac's NWListener over Bonjour.
// NWConnection resolves the Bonjour endpoint automatically — no IP needed.
class MacClient: ObservableObject {
    let endpoint: NWEndpoint

    init(endpoint: NWEndpoint) {
        self.endpoint = endpoint
    }

    // MARK: - Public API

    func start() async throws -> StartResponse {
        try decode(await request("POST", "/start"))
    }

    func getDisplays() async throws -> StartResponse {
        try decode(await request("GET", "/displays"))
    }

    func stop() async throws -> ArrangeResponse {
        try decode(await request("POST", "/stop"))
    }

    func arrange(positions: [DisplayPosition]) async throws -> ArrangeResponse {
        let body = try JSONEncoder().encode(ArrangeRequest(displays: positions))
        return try decode(await request("POST", "/arrange", body: body))
    }

    // MARK: - Internals

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        try JSONDecoder().decode(T.self, from: data)
    }

    private func request(_ method: String, _ path: String, body: Data? = nil) async throws -> Data {
        try await withCheckedThrowingContinuation { cont in
            let conn = NWConnection(to: endpoint, using: .tcp)

            // Use a dedicated serial queue for this connection so all NWConnection
            // callbacks (stateUpdateHandler + receive completions) run on one thread.
            // This makes the `didResume` flag safe to mutate without a lock.
            let q = DispatchQueue(label: "screenrearrange.client", qos: .userInitiated)

            // After conn.cancel() the state transitions to .cancelled, firing the
            // handler a second time.  Guard against that with a one-shot flag.
            var didResume = false
            let finish: (Result<Data, Error>) -> Void = { result in
                // Always called from `q` (serial) so no lock needed.
                guard !didResume else { return }
                didResume = true
                cont.resume(with: result)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    self.send(conn: conn, method: method, path: path, body: body,
                              completion: finish)
                case .failed(let err):
                    finish(.failure(err))
                case .cancelled:
                    // Fired after conn.cancel() — finish() is idempotent so it's
                    // safe to call here; it only acts if we haven't resumed yet
                    // (e.g. external cancellation before .ready).
                    finish(.failure(ClientError.cancelled))
                default:
                    break
                }
            }
            conn.start(queue: q)
        }
    }

    private func send(conn: NWConnection, method: String, path: String, body: Data?,
                      completion: @escaping (Result<Data, Error>) -> Void) {
        var lines = [
            "\(method) \(path) HTTP/1.1",
            "Host: screen-rearrange",
            "Content-Type: application/json",
            "Connection: close",
        ]
        if let body { lines.append("Content-Length: \(body.count)") }
        var req = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if let body { req.append(body) }

        conn.send(content: req, completion: .contentProcessed { err in
            if let err { completion(.failure(err)); conn.cancel(); return }
            self.receive(conn: conn, buf: Data(), completion: completion)
        })
    }

    private func receive(conn: NWConnection, buf: Data,
                         completion: @escaping (Result<Data, Error>) -> Void) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { chunk, _, isDone, err in
            var buf = buf
            if let chunk { buf.append(chunk) }

            if isDone {
                // Server closed the connection — parse out the HTTP body
                let sep = Data("\r\n\r\n".utf8)
                if let range = buf.range(of: sep) {
                    completion(.success(Data(buf[range.upperBound...])))
                } else {
                    completion(.success(buf))
                }
                conn.cancel()
            } else if let err {
                completion(.failure(err))
                conn.cancel()
            } else {
                self.receive(conn: conn, buf: buf, completion: completion)
            }
        }
    }

    enum ClientError: Error {
        case cancelled
    }
}
