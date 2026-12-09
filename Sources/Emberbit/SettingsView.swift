import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @AppStorage("approveFromNotch") private var approveFromNotch = true
    @AppStorage("terminalFirstWhenFront") private var terminalFirstWhenFront = true
    @AppStorage("handOffWhenTerminalFront") private var handOffWhenTerminalFront = true
    @AppStorage("permissionTimeout") private var permissionTimeout: Double = 300
    @AppStorage("soundsOn") private var soundsOn = true
    @AppStorage("attentionSound") private var attentionSound = "Glass"
    @AppStorage("doneSound") private var doneSound = "Hero"
    @AppStorage("screenMode") private var screenMode = "notch"
    @AppStorage("hoverRevealIdle") private var hoverRevealIdle = true
    @AppStorage("spinnerLanguage") private var spinnerLanguage = "en"
    @AppStorage("notifyMode") private var notifyMode = "hidden"
    @AppStorage("avoidMenuOverlap") private var avoidMenuOverlap = true
    @AppStorage("smartSuppress") private var smartSuppress = true
    @AppStorage("muteWhenAway") private var muteWhenAway = true
    @AppStorage("quietHoursOn") private var quietHoursOn = false
    @AppStorage("quietStart") private var quietStart = 23 * 60
    @AppStorage("quietEnd") private var quietEnd = 8 * 60
    @AppStorage("showPlanLimits") private var showPlanLimits = false
    @AppStorage(L10n.defaultsKey) private var appLanguage = "system"
    @ObservedObject private var limits = UsageLimits.shared
    @State private var axTrusted = MenuBarScanner.axTrusted
    @State private var hooksInstalled = HookInstaller.isInstalled()
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var error: String?

    static let sounds = ["Glass", "Hero", "Ping", "Pop", "Purr", "Submarine", "Funk", "Blow", "Bottle", "Frog", "Morse", "Sosumi", "Tink", "Basso"]

    var body: some View {
        Form {
            LanguageSettingsSection()
            Section(L("İzinler", "Permissions")) {
                Toggle(L("Onayları çentikten ver", "Approve from the notch"), isOn: $approveFromNotch)
                Toggle(L("Terminal öndeyse terminalde sor", "Ask in terminal when it's in front"), isOn: $terminalFirstWhenFront)
                    .disabled(!approveFromNotch)
                Toggle(L("O sekmeye geçince bekleyen kartı terminale devret", "Move a waiting card to the terminal when I switch to that tab"), isOn: $handOffWhenTerminalFront)
                    .disabled(!approveFromNotch || !terminalFirstWhenFront)
                LabeledContent(L("Cevapsız kalırsa terminale devret", "Hand off to terminal if unanswered")) {
                    HStack {
                        Slider(value: $permissionTimeout, in: 60...1200, step: 60).frame(width: 160)
                        Text(L("\(Int(permissionTimeout / 60)) dk", "\(Int(permissionTimeout / 60)) min")).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                .disabled(!approveFromNotch)
            }
            AutoApproveSettingsSection()
            PushSettingsSection()
            Section(L("Görünüm", "Appearance")) {
                Picker(L("Ekran", "Screen"), selection: $screenMode) {
                    Text(L("Çentikli ekran", "Notched screen")).tag("notch")
                    Text(L("Fareyi takip et", "Follow mouse")).tag("mouse")
                    Text(L("Aktif ekran", "Active screen")).tag("main")
                }
                Toggle(L("Menülerin ve ikonların üstüne binme", "Don't cover menus and icons"), isOn: $avoidMenuOverlap)
                if avoidMenuOverlap {
                    LabeledContent(L("Uygulama menülerini algıla", "Detect app menus")) {
                        HStack {
                            Text(axTrusted ? L("Erişilebilirlik izni var", "Accessibility permission granted") : L("İzin yok — dar modda", "No permission — compact mode"))
                                .foregroundStyle(axTrusted ? .green : .orange)
                            if !axTrusted {
                                Button(L("İzin ver…", "Allow…")) {
                                    MenuBarScanner.requestAccessibility()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { axTrusted = MenuBarScanner.axTrusted }
                                }
                            }
                        }
                    }
                }
                Toggle(L("Boştayken üzerine gelince adayı aç", "Open the island on hover when idle"), isOn: $hoverRevealIdle)
                Picker(L("Çalışırken gösterilen fiiller", "Verbs shown while working"), selection: $spinnerLanguage) {
                    Text(L("İngilizce (Levitating…)", "English (Levitating…)")).tag("en")
                    Text(L("Türkçe (Demleniyor…)", "Turkish (Demleniyor…)")).tag("tr")
                }
            }
            Section(L("Ses ve bildirim", "Sound & notifications")) {
                Toggle(L("Sesler", "Sounds"), isOn: $soundsOn)
                soundPicker(L("Dikkat sesi", "Attention sound"), selection: $attentionSound)
                soundPicker(L("Bitiş sesi", "Done sound"), selection: $doneSound)
                Picker(L("macOS bildirimi", "macOS notification"), selection: $notifyMode) {
                    Text(L("Kapalı", "Off")).tag("off")
                    Text(L("Ada görünmezken", "When the island isn't visible")).tag("hidden")
                    Text(L("Her zaman", "Always")).tag("always")
                }
                Toggle(L("O oturumun sekmesine bakıyorsam sessiz kal", "Stay quiet if I'm looking at that session's tab"), isOn: $smartSuppress)
                Toggle(L("Ekran kilitliyken ses çalma", "No sounds while the screen is locked"), isOn: $muteWhenAway)
                Toggle(L("Sessiz saatler (ses ve bildirim yok)", "Quiet hours (no sounds or notifications)"), isOn: $quietHoursOn)
                if quietHoursOn {
                    LabeledContent(L("Aralık", "Range")) {
                        HStack(spacing: 6) {
                            hourPicker($quietStart)
                            Text("–")
                            hourPicker($quietEnd)
                        }
                    }
                }
            }
            Section(L("Plan limitleri", "Plan limits")) {
                Toggle(L("5 saatlik / 7 günlük kullanımı göster", "Show 5-hour / 7-day usage"), isOn: $showPlanLimits)
                    .onChange(of: showPlanLimits) { _, _ in limits.refresh(force: true) }
                if showPlanLimits {
                    LabeledContent(L("Durum", "Status")) {
                        HStack {
                            if let e = limits.error {
                                Text(e).foregroundStyle(.orange)
                            } else if limits.fiveHour != nil || limits.sevenDay != nil {
                                Text(limits.tooltip.replacingOccurrences(of: "\n", with: "  ·  ")).foregroundStyle(.secondary)
                            } else {
                                Text(L("Yükleniyor…", "Loading…")).foregroundStyle(.secondary)
                            }
                            Button { limits.refresh(force: true) } label: { Image(systemName: "arrow.clockwise") }
                                .buttonStyle(.borderless)
                        }
                        .font(.callout)
                    }
                }
                Text(L("Claude Code'un Keychain'deki girişi okunur ve yalnızca api.anthropic.com'a gönderilir; hiçbir yere kaydedilmez.", "Claude Code's login is read from the Keychain and sent only to api.anthropic.com; it is never stored anywhere."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Kısayollar", "Shortcuts")) {
                ForEach(HotKeyAction.allCases) { action in
                    LabeledContent(action.title) { ShortcutRecorder(action: action) }
                }
            }
            AgentSettingsSection()
            UpdateSettingsSection()
            Section(L("Sistem", "System")) {
                Toggle(L("Girişte başlat", "Launch at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { self.error = error.localizedDescription; launchAtLogin = SMAppService.mainApp.status == .enabled }
                    }
                LabeledContent(L("Claude Code hook'ları", "Claude Code hooks")) {
                    HStack {
                        Text(hooksInstalled ? L("Kurulu", "Installed") : L("Kurulu değil", "Not installed"))
                            .foregroundStyle(hooksInstalled ? .green : .secondary)
                        Button(hooksInstalled ? L("Kaldır", "Uninstall") : L("Kur", "Install")) {
                            do {
                                if hooksInstalled { try HookInstaller.uninstall() } else { try HookInstaller.install() }
                            } catch { self.error = error.localizedDescription }
                            hooksInstalled = HookInstaller.isInstalled()
                        }
                    }
                }
            }
            if let error {
                Text(error).foregroundStyle(.red).font(.callout)
            }
        }
        .formStyle(.grouped)
        .id(appLanguage) // rebuild every section (incl. sub-section views) when the UI language changes
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in axTrusted = MenuBarScanner.axTrusted }
        .frame(width: 520, height: min(700, (NSScreen.main?.visibleFrame.height ?? 800) - 80))
    }

    private func hourPicker(_ value: Binding<Int>) -> some View {
        Picker("", selection: value) {
            ForEach(0..<48, id: \.self) { i in
                Text(verbatim: String(format: "%02d:%02d", i / 2, i % 2 * 30)).tag(i * 30)
            }
        }
        .labelsHidden()
        .frame(width: 84)
    }

    private func soundPicker(_ title: String, selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            ForEach(Self.sounds, id: \.self) { Text(verbatim: $0).tag($0) }
        }
        .onChange(of: selection.wrappedValue) { _, name in NSSound(named: NSSound.Name(name))?.play() }
        .disabled(!soundsOn)
    }
}
