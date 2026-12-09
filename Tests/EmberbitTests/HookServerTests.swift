import XCTest
@testable import Emberbit

/// Talks to a real HookServer over loopback on a test port (the running app keeps 47811).
final class HookServerTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    static let port: UInt16 = 47_899
    var server: HookServer!

    override func setUp() async throws {
        server = HookServer(port: Self.port)
        try server.start()
        try await Task.sleep(nanoseconds: 200_000_000)
    }

    override func tearDown() async throws {
        server.stop()
        server = nil
        try await Task.sleep(nanoseconds: 150_000_000) // let the port go before the next test binds it
    }

    private func post(_ path: String, body: Data, headers: [String: String] = [:], timeout: TimeInterval = 5) async throws -> (Int, Data) {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(Self.port)\(path)")!)
        req.httpMethod = "POST"
        req.httpBody = body
        req.timeoutInterval = timeout
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await URLSession.shared.data(for: req)
        return ((resp as? HTTPURLResponse)?.statusCode ?? -1, data)
    }

    func testEventIsDeliveredWithHeaders() async throws {
        let got = expectation(description: "event")
        var received: HookServer.Request?
        server.onEvent = { req in received = req; got.fulfill() }
        let (code, _) = try await post("/emberbit/event", body: Data(#"{"a":1}"#.utf8), headers: ["X-Emberbit-TTY": "ttys001"])
        XCTAssertEqual(code, 200)
        await fulfillment(of: [got], timeout: 2)
        XCTAssertEqual(received?.headers["x-emberbit-tty"], "ttys001")
        XCTAssertEqual(received?.body, Data(#"{"a":1}"#.utf8))
    }

    func testLargeBodyIsReceivedCompletely() async throws {
        let got = expectation(description: "event")
        var size = 0
        server.onEvent = { req in size = req.body.count; got.fulfill() }
        let big = Data(repeating: UInt8(ascii: "x"), count: 300_000)
        let (code, _) = try await post("/emberbit/event", body: big)
        XCTAssertEqual(code, 200)
        await fulfillment(of: [got], timeout: 3)
        XCTAssertEqual(size, big.count)
    }

    func testBrowserOriginIsRejected() async throws {
        server.onEvent = { _ in XCTFail("must not be delivered") }
        let (code, _) = try await post("/emberbit/event", body: Data("{}".utf8), headers: ["Origin": "https://evil.example"])
        XCTAssertEqual(code, 403)
    }

    func testUnknownPathIs404AndDebugIsClosed() async throws {
        let (c1, _) = try await post("/nope", body: Data())
        XCTAssertEqual(c1, 404)
        // no EMBERBIT_DEBUG in the test environment
        let (c2, _) = try await post("/emberbit/state", body: Data())
        XCTAssertEqual(c2, 404)
        let (c3, _) = try await post("/emberbit/debug-resolve/allow", body: Data())
        XCTAssertEqual(c3, 404)
    }

    func testPermissionIsHeldUntilAnswered() async throws {
        server.onPermission = { _, reply in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) {
                reply.respond(Data(#"{"ok":true}"#.utf8))
            }
        }
        let start = Date()
        let (code, body) = try await post("/emberbit/permission", body: Data("{}".utf8))
        XCTAssertEqual(code, 200)
        XCTAssertEqual(body, Data(#"{"ok":true}"#.utf8))
        XCTAssertGreaterThan(Date().timeIntervalSince(start), 0.5)
    }

    func testQuestionRouteUsesPermissionHandler() async throws {
        server.onPermission = { _, reply in reply.respond(Data("q".utf8)) }
        let (code, body) = try await post("/emberbit/question", body: Data("{}".utf8))
        XCTAssertEqual(code, 200)
        XCTAssertEqual(String(decoding: body, as: UTF8.self), "q")
    }

    func testReplyOnlyCountsOnce() async throws {
        server.onPermission = { _, reply in
            reply.respond(Data("first".utf8))
            reply.respond(Data("second".utf8))
            XCTAssertTrue(reply.isDone)
        }
        let (_, body) = try await post("/emberbit/permission", body: Data("{}".utf8))
        XCTAssertEqual(String(decoding: body, as: UTF8.self), "first")
    }

    func testClientDisconnectIsReported() async throws {
        let closed = expectation(description: "peer closed")
        server.onPermission = { _, reply in reply.onPeerClosed = { closed.fulfill() } }
        // curl gives up after 1s, like Claude being killed while a card is open
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        p.arguments = ["-s", "-m", "1", "-H", "Expect:", "--data-binary", "{}", "http://127.0.0.1:\(Self.port)/emberbit/permission"]
        try p.run()
        await fulfillment(of: [closed], timeout: 4)
        p.waitUntilExit()
    }

    func testCurlHookCommandEndToEnd() async throws {
        // The exact command shape installed into settings.json, aimed at the test port.
        let got = expectation(description: "event")
        server.onEvent = { req in
            XCTAssertEqual((try? JSONSerialization.jsonObject(with: req.body) as? [String: Any])?["hook_event_name"] as? String, "Stop")
            got.fulfill()
        }
        let cmd = HookInstaller.eventCommand.replacingOccurrences(of: ":\(HookServer.port)/", with: ":\(Self.port)/")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "echo '{\"hook_event_name\":\"Stop\",\"session_id\":\"x\"}' | " + cmd]
        try p.run()
        await fulfillment(of: [got], timeout: 4)
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
    }
}
