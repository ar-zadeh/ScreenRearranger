import Foundation
import Network

// Simple HTTP/1.1 server built on NWListener.
// Advertises itself via Bonjour (_screenrearrange._tcp) so the iOS app
// can discover it without knowing the Mac's IP address.
class HTTPServer {
    static let serviceType = "_screenrearrange._tcp"

    private var listener: NWListener?
    private(set) var isRunning = false
    // Actual port assigned by the OS (known after the listener reaches .ready)
    private(set) var assignedPort: UInt16 = 0

    // Callbacks fired on the main thread for state changes
    var onColorWindowsShown: ((Int) -> Void)?
    var onColorWindowsDismissed: (() -> Void)?
    var onPortAssigned: ((UInt16) -> Void)?

    func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true

        // Bonjour service advertisement — port is auto-assigned by the OS
        let service = NWListener.Service(
            name: "ScreenRearrange",
            type: HTTPServer.serviceType
        )
        listener = try NWListener(service: service, using: params)
        listener?.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                self?.isRunning = (state == .ready)
                if state == .ready, let port = self?.listener?.port?.rawValue {
                    self?.assignedPort = port
                    self?.onPortAssigned?(port)
                }
            }
        }
        listener?.newConnectionHandler = { [weak self] conn in
            self?.accept(conn)
        }
        listener?.start(queue: .global(qos: .userInitiated))
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    // MARK: - Connection handling

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .global(qos: .userInitiated))
        read(connection, buffer: Data())
    }

    private func read(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] chunk, _, _, error in
            guard error == nil else { connection.cancel(); return }
            var buf = buffer
            if let chunk { buf.append(chunk) }

            let separator = Data("\r\n\r\n".utf8)
            guard let headerEnd = buf.range(of: separator) else {
                // Headers not complete yet — keep reading
                self?.read(connection, buffer: buf)
                return
            }

            let headerBytes = buf[..<headerEnd.lowerBound]
            let bodyBytes   = buf[headerEnd.upperBound...]

            guard let headerStr = String(data: headerBytes, encoding: .utf8),
                  let requestLine = headerStr.components(separatedBy: "\r\n").first
            else {
                Self.send(connection, status: 400, body: "Bad Request")
                return
            }

            let parts = requestLine.split(separator: " ", maxSplits: 2).map(String.init)
            guard parts.count >= 2 else {
                Self.send(connection, status: 400, body: "Bad Request")
                return
            }

            let method = parts[0]
            let path   = parts[1]

            // Parse Content-Length for body
            var contentLength = 0
            for line in headerStr.components(separatedBy: "\r\n") {
                if line.lowercased().hasPrefix("content-length:") {
                    contentLength = Int(line.dropFirst("content-length:".count)
                                           .trimmingCharacters(in: .whitespaces)) ?? 0
                }
            }
            let body = contentLength > 0 ? Data(bodyBytes.prefix(contentLength)) : Data()
            self?.route(method: method, path: path, body: body, connection: connection)
        }
    }

    // MARK: - Routing

    private func route(method: String, path: String, body: Data, connection: NWConnection) {
        switch (method, path) {
        case ("GET", "/displays"):
            // No UI work needed — answer immediately from the background queue.
            let infos = DisplayManager.shared.currentDisplayInfos()
            Self.sendJSON(connection, StartResponse(displays: infos))

        case ("POST", "/start"):
            // Window creation must happen on the main thread.
            // Use async (never sync) to avoid deadlocking with the main actor executor.
            DispatchQueue.main.async {
                let infos = ColorWindowManager.shared.show()
                self.onColorWindowsShown?(infos.count)
                Self.sendJSON(connection, StartResponse(displays: infos))
            }

        case ("POST", "/stop"):
            DispatchQueue.main.async {
                ColorWindowManager.shared.dismiss()
                self.onColorWindowsDismissed?()
                Self.sendJSON(connection, ArrangeResponse(success: true, message: "Stopped"))
            }

        case ("POST", "/arrange"):
            guard let request = try? JSONDecoder().decode(ArrangeRequest.self, from: body) else {
                Self.send(connection, status: 400, body: "Invalid JSON body")
                return
            }
            // Dismiss windows on main thread, then apply display config (thread-safe
            // Core Graphics call) and respond — all chained to avoid a sync deadlock.
            DispatchQueue.main.async {
                ColorWindowManager.shared.dismiss()
                self.onColorWindowsDismissed?()
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try DisplayManager.shared.apply(positions: request.displays)
                        Self.sendJSON(connection, ArrangeResponse(success: true, message: "Applied"))
                    } catch {
                        Self.sendJSON(connection, ArrangeResponse(success: false, message: error.localizedDescription))
                    }
                }
            }

        default:
            Self.send(connection, status: 404, body: "Not Found")
        }
    }

    // MARK: - Response helpers

    private static func sendJSON<T: Encodable>(_ connection: NWConnection, _ value: T) {
        let data = (try? JSONEncoder().encode(value)) ?? Data("{}".utf8)
        let body = String(data: data, encoding: .utf8) ?? "{}"
        send(connection, status: 200, body: body, contentType: "application/json")
    }

    private static func send(
        _ connection: NWConnection,
        status: Int,
        body: String,
        contentType: String = "text/plain"
    ) {
        let statusText: String
        switch status {
        case 200: statusText = "OK"
        case 400: statusText = "Bad Request"
        case 404: statusText = "Not Found"
        default:  statusText = "Error"
        }
        let bodyData = Data(body.utf8)
        let header = [
            "HTTP/1.1 \(status) \(statusText)",
            "Content-Type: \(contentType); charset=utf-8",
            "Content-Length: \(bodyData.count)",
            "Connection: close",
            "", ""
        ].joined(separator: "\r\n")
        let response = Data(header.utf8) + bodyData
        connection.send(content: response, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
