import Foundation
import SwiftUI

/// In-code localization. The app ships as a bare executable inside a hand-made .app (no resource bundle),
/// so there are no .lproj tables: every UI string is written as `L("Türkçe", "English")` at its call site.
enum L10n {
    /// UserDefaults key of the language setting: "system" | "tr" | "en".
    static let defaultsKey = "appLanguage"

    /// Tests force a language here (overrides the user setting).
    nonisolated(unsafe) static var override: String?

    /// Resolves a setting value against the preferred-language list. Returns true for Turkish.
    static func resolveTurkish(setting: String?, preferred: [String]) -> Bool {
        switch setting {
        case "tr": return true
        case "en": return false
        default: return preferred.first?.lowercased().hasPrefix("tr") ?? false
        }
    }

    static var isTurkish: Bool {
        resolveTurkish(setting: override ?? UserDefaults.standard.string(forKey: defaultsKey),
                       preferred: Locale.preferredLanguages)
    }

    /// Locale for date formatting that matches the UI language.
    static var locale: Locale { Locale(identifier: isTurkish ? "tr_TR" : "en_US") }

    /// English count + noun with a naive plural: count(1, "task") = "1 task", count(3, "task") = "3 tasks".
    static func count(_ n: Int, _ one: String, _ many: String? = nil) -> String {
        "\(n) " + (n == 1 ? one : (many ?? one + "s"))
    }
}

/// Picks the Turkish or English text according to the active UI language.
func L(_ tr: String, _ en: String) -> String { L10n.isTurkish ? tr : en }

/// "Dil / Language" picker for the Settings window.
struct LanguageSettingsSection: View {
    @AppStorage(L10n.defaultsKey) private var appLanguage = "system"

    var body: some View {
        Section(L("Dil", "Language")) {
            Picker(selection: $appLanguage) {
                Text(verbatim: L("Sistem", "System")).tag("system")
                Text(verbatim: "Türkçe").tag("tr")
                Text(verbatim: "English").tag("en")
            } label: {
                Text(verbatim: "Dil / Language")
            }
        }
    }
}
