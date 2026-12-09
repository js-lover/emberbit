import Foundation

/// One-time move from earlier names — "Perchy" (io.github.js-lover.perchy) and "Clawd Notch"
/// (dev.local.clawdnotch): settings, stats and the image cache. Newest name wins.
/// Hooks are re-installed by HookInstaller (legacy URL detection).
enum LegacyMigration {
    /// (bundle id, folder name), newest first.
    static let legacy = [("io.github.js-lover.perchy", "Perchy"), ("dev.local.clawdnotch", "ClawdNotch")]
    static let doneKey = "migratedFromLegacyNames"

    static func run(defaults: UserDefaults = .standard, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        guard !defaults.bool(forKey: doneKey) else { return }
        defer { defaults.set(true, forKey: doneKey) }
        let lib = home.appendingPathComponent("Library")
        let fm = FileManager.default
        for (bundleId, folder) in legacy {
            migrateDefaults(from: lib.appendingPathComponent("Preferences/\(bundleId).plist"), to: defaults)
            for sub in ["Application Support", "Caches"] {
                let src = lib.appendingPathComponent("\(sub)/\(folder)"), dst = lib.appendingPathComponent("\(sub)/Emberbit")
                guard fm.fileExists(atPath: src.path), !fm.fileExists(atPath: dst.path) else { continue }
                try? fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? fm.copyItem(at: src, to: dst)
            }
        }
        // The old names' own "already migrated" markers mean nothing here.
        defaults.removeObject(forKey: "migratedFromClawdNotch")
    }

    /// Copies keys the new domain doesn't have yet. Window frames etc. are copied too; harmless.
    static func migrateDefaults(from plist: URL, to defaults: UserDefaults) {
        guard let old = NSDictionary(contentsOf: plist) as? [String: Any] else { return }
        for (k, v) in old where defaults.object(forKey: k) == nil {
            defaults.set(v, forKey: k)
        }
    }
}
