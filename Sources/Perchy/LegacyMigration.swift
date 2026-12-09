import Foundation

/// One-time move from the pre-release name "Clawd Notch" (bundle id dev.local.clawdnotch):
/// settings, stats and the image cache. Hooks are re-installed by HookInstaller (legacy URL detection).
enum LegacyMigration {
    static let legacyBundleId = "dev.local.clawdnotch"
    static let doneKey = "migratedFromClawdNotch"

    static func run(defaults: UserDefaults = .standard, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        guard !defaults.bool(forKey: doneKey) else { return }
        defer { defaults.set(true, forKey: doneKey) }
        let lib = home.appendingPathComponent("Library")
        migrateDefaults(from: lib.appendingPathComponent("Preferences/\(legacyBundleId).plist"), to: defaults)
        let fm = FileManager.default
        for (old, new) in [("Application Support/ClawdNotch", "Application Support/Perchy"), ("Caches/ClawdNotch", "Caches/Perchy")] {
            let src = lib.appendingPathComponent(old), dst = lib.appendingPathComponent(new)
            guard fm.fileExists(atPath: src.path), !fm.fileExists(atPath: dst.path) else { continue }
            try? fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.copyItem(at: src, to: dst)
        }
    }

    /// Copies keys the new domain doesn't have yet. Window frames etc. are copied too; harmless.
    static func migrateDefaults(from plist: URL, to defaults: UserDefaults) {
        guard let old = NSDictionary(contentsOf: plist) as? [String: Any] else { return }
        for (k, v) in old where defaults.object(forKey: k) == nil {
            defaults.set(v, forKey: k)
        }
    }
}
