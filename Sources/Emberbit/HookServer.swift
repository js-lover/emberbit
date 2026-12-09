import Foundation
import Network

/// Tiny loopback-only HTTP server that receives Claude Code hook payloads.
///
/// Routes:
///   POST /emberbit/event       -> fire-and-forget event, answered immediately
///   POST /emberbit/permission  -> held open until the user decides in the notch;
///                                    the response body becomes the hook's stdout.
final class HookServer {
    static let port: UInt16 = 47811
    /// Port this instance listens on (tests use a different one so they don't clash with the running app).
    let listenPort: UInt16

    init(port: UInt16 = HookServer.port) { listenPort = port }

    deinit { listener?.cancel() }

    /// Stops accepting connections and frees the port.
    func stop() {
        listener?.cancel()
        listener = nil
    }

    struct Request {
        let path: String
        let headers: [String: String]
        let body: Data
    }

    /// Old names' URL prefixes and header prefixes, mapped to the current ones.
    static let legacyPrefixes = [("/clawd-notch/", "x-clawd-"), ("/perchy/", "x-perchy-")]

    static func migrated(_ r: Request) -> Request {
        var path = r.path
        var headers = r.headers
        for (oldPath, oldHeader) in legacyPrefixes {
            if path.hasPrefix(oldPath) { path = "/emberbit/" + path.dropFirst(oldPath.count) }
            for (k, v) in r.headers where k.hasPrefix(oldHeader) {
                let key = "x-emberbit-" + k.dropFirst(oldHeader.count)
                if r.headers[key] == nil { headers[key] = v }
                headers[k] = nil
            }
        }
        return Request(path: path, headers: headers, body: r.body)
    }

    /// Reply handle for a held-open permission request. Safe to call from any thread, only first call counts.
    final class Reply {
        private let lock = NSLock()
        private var done = false
        private let send: (Data) -> Void
        var onPeerClosed: (() -> Void)?

        init(send: @escaping (Data) -> Void) { self.send = send }

        func respond(_ body: Data) {
            lock.lock(); defer { lock.unlock() }
            guard !done else { return }
            done = true
            send(body)
        }

        var isDone: Bool { lock.lock(); defer { lock.unlock() }; return done }

        fileprivate func peerClosed() {
            lock.lock()
            let wasDone = done
            done = true
            lock.unlock()
            if !wasDone { onPeerClosed?() }
        }
    }

    var onEvent: ((Request) -> Void)?
    var onPermission: ((Request, Reply) -> Void)?
    /// Debug snapshot of app state, served at GET /emberbit/state.
    var stateProvider: (() -> Data)?
    /// Debug-only (EMBERBIT_DEBUG=1): resolve the oldest pending permission without clicking.
    var debugResolve: ((String) -> Void)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "emberbit.hookserver")

    func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: listenPort)!)
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] conn in
            guard let self else { conn.cancel(); return }
            self.accept(conn)
        }
        listener.stateUpdateHandler = { state in
            if case .failed(let err) = state { NSLog("Emberbit listener failed: \(err)") }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func accept(_ conn: NWConnection) {
        // Loopback only.
        if case .hostPort(let host, _) = conn.endpoint {
            let h = "\(host)"
            if !(h.hasPrefix("127.") || h == "::1" || h.contains("localhost")) { conn.cancel(); return }
        }
        let handler = Connection(conn: conn, server: self)
        handler.start()
    }

    fileprivate func dispatch(_ req: Request, conn: Connection) {
        // Browsers always send Origin on cross-site POSTs; curl never does. Reject to block CSRF from web pages.
        if req.headers["origin"] != nil {
            conn.reply(status: "403 Forbidden", body: Data())
            return
        }
        // Hooks installed before the rename to Emberbit (old path + X-Clawd-* headers) keep working.
        let req = Self.migrated(req)
        switch req.path {
        case "/emberbit/event":
            conn.reply(status: "200 OK", body: Data())
            onEvent?(req)
        case "/emberbit/permission", "/emberbit/question":
            let reply = Reply { body in conn.reply(status: "200 OK", body: body) }
            conn.watchForClose { reply.peerClosed() }
            if let onPermission { onPermission(req, reply) } else { reply.respond(Data()) }
        case let p where p.hasPrefix("/emberbit/debug-resolve/"):
            guard ProcessInfo.processInfo.environment["EMBERBIT_DEBUG"] == "1", let debugResolve else {
                conn.reply(status: "404 Not Found", body: Data()); return
            }
            let choice = String(p.dropFirst("/emberbit/debug-resolve/".count))
            DispatchQueue.main.async { debugResolve(choice) }
            conn.reply(status: "200 OK", body: Data())
        case "/emberbit/state":
            guard ProcessInfo.processInfo.environment["EMBERBIT_DEBUG"] == "1" else {
                conn.reply(status: "404 Not Found", body: Data()); return
            }
            let body = stateProvider.map { p in DispatchQueue.main.sync { p() } } ?? Data()
            conn.reply(status: "200 OK", body: body)
        default:
            conn.reply(status: "404 Not Found", body: Data())
        }
    }

    // MARK: - Connection

    fileprivate final class Connection {
        let conn: NWConnection
        weak var server: HookServer?
        var buffer = Data()
        var sentContinue = false
        var parsed = false
        var selfRef: Connection?

        init(conn: NWConnection, server: HookServer) {
            self.conn = conn
            self.server = server
        }

        func start() {
            selfRef = self
            conn.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled: self?.selfRef = nil
                default: break
                }
            }
            conn.start(queue: server?.queue ?? .global())
            receive()
        }

        private func receive() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
                guard let self else { return }
                if let data { self.buffer.append(data) }
                if let req = self.tryParse() {
                    self.parsed = true
                    self.server?.dispatch(req, conn: self)
                    return
                }
                if isComplete || error != nil || self.buffer.count > 8 << 20 {
                    self.conn.cancel()
                    return
                }
                self.receive()
            }
        }

        private func tryParse() -> Request? {
            guard let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) else { return nil }
            guard let head = String(data: buffer[buffer.startIndex..<headerEnd.lowerBound], encoding: .utf8) else { return nil }
            let lines = head.components(separatedBy: "\r\n")
            guard let requestLine = lines.first else { return nil }
            let parts = requestLine.split(separator: " ")
            guard parts.count >= 2 else { return nil }
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let idx = line.firstIndex(of: ":") else { continue }
                let key = line[..<idx].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
                headers[key] = value
            }
            let length = Int(headers["content-length"] ?? "0") ?? 0
            let bodyStart = headerEnd.upperBound
            let available = buffer.distance(from: bodyStart, to: buffer.endIndex)
            if available < length {
                if headers["expect"]?.lowercased() == "100-continue", !sentContinue {
                    sentContinue = true
                    conn.send(content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), completion: .contentProcessed { _ in })
                }
                return nil
            }
            let body = buffer[bodyStart..<buffer.index(bodyStart, offsetBy: length)]
            return Request(path: String(parts[1]), headers: headers, body: Data(body))
        }

        func watchForClose(_ onClose: @escaping () -> Void) {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, isComplete, error in
                if isComplete || error != nil { onClose(); return }
                self?.watchForClose(onClose)
            }
        }

        func reply(status: String, body: Data) {
            var head = "HTTP/1.1 \(status)\r\n"
            head += "Content-Type: application/json\r\n"
            head += "Content-Length: \(body.count)\r\n"
            head += "Connection: close\r\n\r\n"
            var out = Data(head.utf8)
            out.append(body)
            conn.send(content: out, completion: .contentProcessed { [weak self] _ in
                self?.conn.cancel()
            })
        }
    }
}
