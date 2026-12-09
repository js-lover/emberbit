import XCTest
@testable import Emberbit

final class LegacyMigrationTests: XCTestCase {
    func testDefaultsAndFilesAreCopiedOnce() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("emberbit-home-\(UUID().uuidString)")
        let prefs = home.appendingPathComponent("Library/Preferences")
        try FileManager.default.createDirectory(at: prefs, withIntermediateDirectories: true)
        (["soundsOn": false, "appLanguage": "en"] as NSDictionary)
            .write(to: prefs.appendingPathComponent("dev.local.clawdnotch.plist"), atomically: true)
        let oldStats = home.appendingPathComponent("Library/Application Support/ClawdNotch")
        try FileManager.default.createDirectory(at: oldStats, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: oldStats.appendingPathComponent("stats.json"))
        defer { try? FileManager.default.removeItem(at: home) }

        let d = UserDefaults(suiteName: "emberbit-test-\(UUID().uuidString)")!
        d.set("tr", forKey: "appLanguage") // already set in the new app: keep it
        LegacyMigration.run(defaults: d, home: home)
        XCTAssertEqual(d.object(forKey: "soundsOn") as? Bool, false)
        XCTAssertEqual(d.string(forKey: "appLanguage"), "tr")
        XCTAssertTrue(FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Application Support/Emberbit/stats.json").path))

        d.removeObject(forKey: "soundsOn")
        LegacyMigration.run(defaults: d, home: home)
        XCTAssertNil(d.object(forKey: "soundsOn"), "runs only once")
    }

    func testOldHookRequestsAreMapped() {
        let r = HookServer.migrated(.init(path: "/clawd-notch/permission", headers: ["x-clawd-tty": "ttys001", "host": "x"], body: Data()))
        XCTAssertEqual(r.path, "/emberbit/permission")
        XCTAssertEqual(r.headers["x-emberbit-tty"], "ttys001")
        XCTAssertEqual(r.headers["host"], "x")
        let n = HookServer.migrated(.init(path: "/emberbit/event", headers: ["x-emberbit-tty": "a"], body: Data()))
        XCTAssertEqual(n.path, "/emberbit/event")
    }

    func testLegacyHooksCountAsOursAndOutdated() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("emberbit-settings-\(UUID().uuidString).json")
        setenv("EMBERBIT_SETTINGS_PATH", path.path, 1)
        defer { unsetenv("EMBERBIT_SETTINGS_PATH"); try? FileManager.default.removeItem(at: path)
                try? FileManager.default.removeItem(at: path.deletingLastPathComponent().appendingPathComponent("settings.json.emberbit.bak")) }
        try Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"curl http://127.0.0.1:47811/clawd-notch/event"}]}]}}"#.utf8).write(to: path)
        XCTAssertTrue(HookInstaller.isInstalled())
        XCTAssertTrue(HookInstaller.isOutdated())
        try HookInstaller.install()
        let s = try String(contentsOf: path, encoding: .utf8)
        XCTAssertFalse(s.contains("/clawd-notch/"), "old entries replaced")
        XCTAssertTrue(s.contains("/emberbit/event"))
        XCTAssertFalse(HookInstaller.isOutdated())
    }

    func testPerchyNameIsMigratedToo() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("emberbit-home-\(UUID().uuidString)")
        let prefs = home.appendingPathComponent("Library/Preferences")
        try FileManager.default.createDirectory(at: prefs, withIntermediateDirectories: true)
        (["soundsOn": true, "migratedFromClawdNotch": true] as NSDictionary)
            .write(to: prefs.appendingPathComponent("io.github.js-lover.perchy.plist"), atomically: true)
        (["soundsOn": false, "doneSound": "Hero"] as NSDictionary)
            .write(to: prefs.appendingPathComponent("dev.local.clawdnotch.plist"), atomically: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let d = UserDefaults(suiteName: "emberbit-test-\(UUID().uuidString)")!
        LegacyMigration.run(defaults: d, home: home)
        XCTAssertEqual(d.object(forKey: "soundsOn") as? Bool, true, "newest name (Perchy) wins")
        XCTAssertEqual(d.string(forKey: "doneSound"), "Hero", "older name fills the gaps")
        XCTAssertNil(d.object(forKey: "migratedFromClawdNotch"))
    }

    func testPerchyHookRequestsAreMapped() {
        let r = HookServer.migrated(.init(path: "/perchy/question", headers: ["x-perchy-env": "tmux=%1"], body: Data()))
        XCTAssertEqual(r.path, "/emberbit/question")
        XCTAssertEqual(r.headers["x-emberbit-env"], "tmux=%1")
        XCTAssertNil(r.headers["x-perchy-env"])
    }
}
