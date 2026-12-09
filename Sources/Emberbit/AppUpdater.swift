import AppKit
import Sparkle
import SwiftUI

/// Sparkle 2 wrapper. Completely inert (no updater object, no menu item, no network) unless
/// Info.plist carries both a feed URL (SUFeedURL) and an EdDSA public key (SUPublicEDKey).
@MainActor
final class AppUpdater: NSObject {
    static let shared = AppUpdater()
    static let autoUpdateKey = "autoUpdate"

    private var controller: SPUStandardUpdaterController?

    /// Pure check so tests can feed in any Info.plist dictionary.
    nonisolated static func isConfigured(info: [String: Any]?) -> Bool {
        func nonEmpty(_ k: String) -> Bool {
            !((info?[k] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard nonEmpty("SUFeedURL"), nonEmpty("SUPublicEDKey"),
              let url = URL(string: (info?["SUFeedURL"] as? String ?? "").trimmingCharacters(in: .whitespaces)),
              url.scheme == "https" || url.scheme == "http" else { return false }
        return true
    }

    var isConfigured: Bool { Self.isConfigured(info: Bundle.main.infoDictionary) }
    var isRunning: Bool { controller != nil }

    func start() {
        guard controller == nil, isConfigured else { return }
        let c = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        controller = c
        applyAutomatic(UserDefaults.standard.object(forKey: Self.autoUpdateKey) as? Bool ?? true)
        c.startUpdater()
    }

    func applyAutomatic(_ on: Bool) {
        guard let updater = controller?.updater else { return }
        updater.automaticallyChecksForUpdates = on
        updater.automaticallyDownloadsUpdates = on
    }

    @objc func checkForUpdates(_ sender: Any?) {
        controller?.checkForUpdates(sender)
    }

    /// "Güncellemeleri denetle…" for the status menu, or nil when updates are off.
    func menuItem() -> NSMenuItem? {
        guard let controller else { return nil }
        let i = NSMenuItem(title: L("Güncellemeleri denetle…", "Check for updates…"), action: #selector(checkForUpdates(_:)), keyEquivalent: "")
        i.target = self
        i.isEnabled = controller.updater.canCheckForUpdates
        return i
    }
}

/// Settings row; renders nothing while updates aren't configured.
struct UpdateSettingsSection: View {
    @AppStorage(AppUpdater.autoUpdateKey) private var autoUpdate = true

    var body: some View {
        if AppUpdater.shared.isRunning {
            Section(L("Güncellemeler", "Updates")) {
                Toggle(L("Otomatik güncelle", "Update automatically"), isOn: $autoUpdate)
                    .onChange(of: autoUpdate) { _, on in AppUpdater.shared.applyAutomatic(on) }
                Button(L("Şimdi denetle…", "Check now…")) { AppUpdater.shared.checkForUpdates(nil) }
            }
        }
    }
}
