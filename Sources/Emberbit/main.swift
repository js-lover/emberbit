import AppKit
import Carbon
import SwiftUI
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = SessionStore()
    let server = HookServer()
    var controller: NotchController!
    var statusItem: NSStatusItem!
    let notifier = Notifier()
    let stats = StatsStore()
    var settingsWindow: NSWindow?
    var statsWindow: NSWindow?
    var serverError: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.stats = stats
        controller = NotchController(store: store)
        controller.start()
        AppUpdater.shared.start()

        server.onEvent = { [weak self] req in
            guard let raw = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any] else { return }
            let json = AgentEvents.normalize(raw, agent: req.headers["x-emberbit-agent"])
            let term = req.headers["x-emberbit-term"]
            let tty = req.headers["x-emberbit-tty"]
            let env = req.headers["x-emberbit-env"]
            Task { @MainActor in self?.store.handle(event: json, termApp: term, tty: tty, env: env) }
        }
        server.onPermission = { [weak self] req, reply in
            guard let raw = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any] else {
                reply.respond(Data()); return
            }
            let json = AgentEvents.normalize(raw, agent: req.headers["x-emberbit-agent"])
            let term = req.headers["x-emberbit-term"]
            let tty = req.headers["x-emberbit-tty"]
            let env = req.headers["x-emberbit-env"]
            Task { @MainActor in
                guard let self else { reply.respond(Data()); return }
                self.store.handlePermission(json: json, termApp: term, tty: tty, env: env, reply: reply)
            }
        }
        server.stateProvider = { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return Data() }
                let sessions = self.store.ordered.map { s -> [String: Any] in
                    ["id": s.id, "name": s.name, "activity": "\(s.activity)", "status": s.statusText,
                     "todos": s.todos.count, "tools": s.toolCount, "term": s.termApp ?? ""]
                }
                let obj: [String: Any] = ["sessions": sessions, "permissions": self.store.permissions.map { $0.toolName },
                                          "wings": "\(Int(self.controller.leftWing))/\(Int(self.controller.rightWing)) ax=\(MenuBarScanner.axTrusted)",
                                          "mode": "\(self.controller.mode)", "island": "\(self.controller.islandSize)", "hover": self.controller.hovering, "mouse": "\(NSEvent.mouseLocation)"]
                return (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted])) ?? Data()
            }
        }
        server.debugResolve = { [weak self] choice in
            MainActor.assumeIsolated {
                guard let self, let p = self.store.permissions.first else { return }
                if choice == "answer" {
                    var answers: [String: String] = [:]
                    for q in p.questions { answers[q.question] = q.options.first?.label ?? "" }
                    self.store.answer(p.id, answers: answers)
                    return
                }
                let c: PermissionChoice = ["allow": .allow, "deny": .deny, "always": .allowAlways][choice] ?? .terminal
                self.store.resolve(p.id, c)
            }
        }
        do { try server.start() } catch { serverError = error.localizedDescription }

        setupStatusItem()
        setupHotKeys()
        NotificationCenter.default.addObserver(forName: .emberbitHotKeysChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setupHotKeys() }
        }
        NotificationCenter.default.addObserver(forName: .emberbitHotKeysPause, object: nil, queue: .main) { _ in
            HotKeys.unregisterAll()
        }
        NotificationCenter.default.addObserver(forName: .emberbitOpenSettings, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.openSettings() }
        }
        NotificationCenter.default.addObserver(forName: .emberbitOpenStats, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.openStats() }
        }
        _ = SystemState.shared
        _ = QuietState.shared
        UsageLimits.shared.start()
        DispatchQueue.global(qos: .background).async { ImageAttachments.cleanup() }

        store.onNotify = { [weak self] title, body, sid in
            guard let self else { return }
            let mode = UserDefaults.standard.string(forKey: "notifyMode") ?? "hidden"
            if Quiet.notificationsMuted { return }
            if mode == "always" || (mode == "hidden" && !self.controller.islandInView) {
                self.notifier.post(title: title, body: body, sessionId: sid)
            }
        }
        notifier.onClick = { [weak self] sid in
            guard let self else { return }
            self.store.focusTerminal(for: self.store.session(sid))
        }

        // Upgrade our own hook entries in place when they predate the current command format.
        if HookInstaller.isInstalled() && HookInstaller.isOutdated() { try? HookInstaller.install() }
        for inst in AgentHookInstaller.all where inst.isInstalled() && inst.isOutdated() { try? inst.install() }

        if HookInstaller.isInstalled() && !MenuBarScanner.axTrusted && !UserDefaults.standard.bool(forKey: "askedAX") {
            UserDefaults.standard.set(true, forKey: "askedAX")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.askAccessibility() }
        }

        if !HookInstaller.isInstalled() && !UserDefaults.standard.bool(forKey: "askedInstall") {
            UserDefaults.standard.set(true, forKey: "askedInstall")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.askInstall() }
        }
    }

    // MARK: Hot keys

    private func setupHotKeys() {
        HotKeys.unregisterAll()
        for action in HotKeyAction.allCases {
            guard let b = action.current() else { continue }
            HotKeys.register(id: action.hotKeyId, keyCode: Int(b.keyCode), mods: b.mods) { [weak self] in self?.perform(action) }
        }
    }

    private func perform(_ action: HotKeyAction) {
        switch action {
        case .peek:
            controller.togglePeek()
        case .allow, .deny:
            guard let p = store.permissions.first, !p.terminalOnly else { return }
            store.resolve(p.id, action == .allow ? .allow : .deny)
        case .terminal:
            store.focusTerminal(for: store.displayed)
        case .next, .prev:
            guard store.cycleSelection(action == .next ? 1 : -1) != nil else { return }
            controller.flash(seconds: 4)
        }
    }

    // MARK: Menu

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = MascotRenderer.statusIcon()
        statusItem.button?.toolTip = "Emberbit"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    @objc func showAbout() {
        let text = L("Claude Code, Codex, Gemini CLI ve Antigravity oturumlarını MacBook çentiğinde gösteren açık kaynak yardımcı.\n\nEmberbit bağımsız bir projedir; Anthropic, OpenAI veya Google ile bağlantılı değildir ve onlar tarafından desteklenmez. Claude, Anthropic PBC'nin ticari markasıdır.\n\nMIT lisansı · github.com/js-lover/emberbit",
                     "Open-source companion that shows Claude Code, Codex, Gemini CLI and Antigravity sessions in the MacBook notch.\n\nEmberbit is an independent project, not affiliated with or endorsed by Anthropic, OpenAI or Google. Claude is a trademark of Anthropic PBC.\n\nMIT License · github.com/js-lover/emberbit")
        let credits = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let title = NSMenuItem(title: "Emberbit", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        if let serverError {
            let e = NSMenuItem(title: L("Sunucu hatası: \(serverError)", "Server error: \(serverError)"), action: nil, keyEquivalent: "")
            e.isEnabled = false
            menu.addItem(e)
        }
        menu.addItem(.separator())

        let installed = HookInstaller.isInstalled()
        menu.addItem(item(installed ? L("Hook'ları kaldır", "Uninstall hooks") : L("Hook'ları kur…", "Install hooks…"), #selector(toggleHooks)))
        menu.addItem(item(L("Demo göster", "Show demo"), #selector(runDemo), key: "d"))
        let peekItem = item(L("Adayı aç / kapat   ⌥⌘C", "Open / close island   ⌥⌘C"), #selector(peek))
        menu.addItem(peekItem)
        let keys = NSMenuItem(title: L("⌥⌘↩ izin · ⌥⌘⌫ ret · ⌥⌘T terminal · ⌥⌘[ ] oturum", "⌥⌘↩ allow · ⌥⌘⌫ deny · ⌥⌘T terminal · ⌥⌘[ ] session"), action: nil, keyEquivalent: "")
        keys.isEnabled = false
        menu.addItem(keys)
        let screenItem = NSMenuItem(title: L("Ekran", "Screen"), action: nil, keyEquivalent: "")
        let screenMenu = NSMenu()
        for (title, key) in [(L("Çentikli ekran", "Notched screen"), "notch"), (L("Fareyi takip et", "Follow mouse"), "mouse"), (L("Aktif ekran", "Active screen"), "main")] {
            let i = item(title, #selector(chooseScreen(_:)))
            i.representedObject = key
            i.state = controller.screenMode == key ? .on : .off
            screenMenu.addItem(i)
        }
        screenItem.submenu = screenMenu
        menu.addItem(screenItem)
        menu.addItem(.separator())

        let approve = item(L("Onayları çentikten ver", "Approve from the notch"), #selector(toggleApprove))
        approve.state = store.approveFromNotch ? .on : .off
        menu.addItem(approve)
        let front = item(L("Terminal öndeyse terminalde sor", "Ask in terminal when it's in front"), #selector(toggleTerminalFirst))
        front.state = store.terminalFirstWhenFront ? .on : .off
        front.isEnabled = store.approveFromNotch
        menu.addItem(front)
        let sounds = item(L("Sesler", "Sounds"), #selector(toggleSounds))
        sounds.state = store.soundsOn ? .on : .off
        menu.addItem(sounds)
        let mute = item(QuietState.shared.isMuted ? L("Sessizden çıkar", "Unmute alerts") : L("Sessize al (DND)", "Mute alerts (DND)"), #selector(toggleManualMute))
        mute.state = QuietState.shared.isMuted ? .on : .off
        menu.addItem(mute)
        let login = item(L("Girişte başlat", "Launch at login"), #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let today = stats.today
        let todayItem = NSMenuItem(title: L("Bugün: \(today.tasks) görev · \(StatsStore.duration(today.seconds))", "Today: \(L10n.count(today.tasks, "task")) · \(StatsStore.duration(today.seconds))"), action: nil, keyEquivalent: "")
        todayItem.isEnabled = false
        menu.addItem(todayItem)
        menu.addItem(item(L("İstatistikler…", "Statistics…"), #selector(openStats), key: "i"))
        if let update = AppUpdater.shared.menuItem() { menu.addItem(update) }
        menu.addItem(item(L("Emberbit Hakkında", "About Emberbit"), #selector(showAbout)))
        menu.addItem(item(L("Ayarlar…", "Settings…"), #selector(openSettings), key: ","))
        menu.addItem(item(L("Çıkış", "Quit"), #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    private func askInstall() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = L("Claude Code hook'larını kurayım mı?", "Install the Claude Code hooks?")
        a.informativeText = L("Emberbit'in Claude Code görevlerini çentikte gösterebilmesi için ~/.claude/settings.json dosyasına birkaç hook eklenecek. Mevcut ayarlar korunur ve settings.json.emberbit.bak olarak yedeklenir. Menüden istediğin zaman kaldırabilirsin.", "To show Claude Code's tasks in the notch, a few hooks will be added to ~/.claude/settings.json. Your existing settings are kept and backed up as settings.json.emberbit.bak. You can remove them from the menu at any time.")
        a.addButton(withTitle: L("Kur", "Install"))
        a.addButton(withTitle: L("Şimdi değil", "Not now"))
        if a.runModal() == .alertFirstButtonReturn { installHooks() }
    }

    private func askAccessibility() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = L("Ada menülerin üstüne binmesin mi?", "Keep the island from covering menus?")
        a.informativeText = L("Emberbit, çentiğin yanındaki boş alanı ölçüp kanatlarını ona göre daraltabilir. Bunun için öndeki uygulamanın menü konumlarını okuması gerekiyor (Erişilebilirlik izni). Yalnızca menü konumları okunur.\n\nİzin vermezsen ada dar modda çalışır (maskot + ✻).", "Emberbit can measure the free space next to the notch and narrow its wings to fit. To do that it needs to read the menu positions of the frontmost app (Accessibility permission). Only menu positions are read.\n\nWithout permission the island runs in compact mode (mascot + ✻).")
        a.addButton(withTitle: L("İzin ver…", "Allow…"))
        a.addButton(withTitle: L("Dar modda kalsın", "Stay compact"))
        if a.runModal() == .alertFirstButtonReturn { MenuBarScanner.requestAccessibility() }
    }

    private func installHooks() {
        do {
            try HookInstaller.install()
            notify(L("Hook'lar kuruldu", "Hooks installed"), L("Yeni başlattığın Claude Code oturumları çentikte görünecek. Açık oturumlarda /hooks menüsünü açıp kapatman yeterli.", "New Claude Code sessions will appear in the notch. For sessions already open, just open and close the /hooks menu."))
        } catch {
            notify(L("Kurulum başarısız", "Installation failed"), error.localizedDescription)
        }
    }

    private func notify(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    @objc private func toggleHooks() {
        if HookInstaller.isInstalled() {
            do { try HookInstaller.uninstall() } catch { notify(L("Kaldırma başarısız", "Uninstall failed"), error.localizedDescription) }
        } else {
            installHooks()
        }
    }

    @objc private func toggleApprove() { store.approveFromNotch.toggle() }
    @objc private func openStats() {
        if statsWindow == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.contentView = NSHostingView(rootView: StatsView(stats: stats))
            w.isReleasedWhenClosed = false
            w.center()
            statsWindow = w
        }
        statsWindow?.title = L("Emberbit İstatistikleri", "Emberbit Statistics")
        NSApp.activate(ignoringOtherApps: true)
        statsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.contentView = NSHostingView(rootView: SettingsView())
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        settingsWindow?.title = L("Emberbit Ayarları", "Emberbit Settings")
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func chooseScreen(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        controller.screenMode = key
        controller.layout()
    }
    @objc private func toggleTerminalFirst() { store.terminalFirstWhenFront.toggle() }
    @objc private func toggleSounds() { store.soundsOn.toggle() }
    @objc private func toggleManualMute() { QuietState.shared.toggleMute() }
    @objc private func peek() { controller.togglePeek() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            notify(L("Girişte başlatma ayarlanamadı", "Couldn't change launch at login"), error.localizedDescription)
        }
    }

    // MARK: Demo

    @objc private func runDemo() {
        store.clearDemos()
        let sid = "demo-\(Int(Date().timeIntervalSince1970))"
        let cwd = "/Users/demo/emberbit-demo"
        func ev(_ name: String, _ extra: [String: Any] = [:]) -> [String: Any] {
            var d: [String: Any] = ["session_id": sid, "cwd": cwd, "hook_event_name": name]
            d.merge(extra) { $1 }
            return d
        }
        func tool(_ name: String, _ input: [String: Any]) -> [String: Any] {
            ev("PreToolUse", ["tool_name": name, "tool_input": input])
        }
        func todos(_ states: [String]) -> [String: Any] {
            let items = [
                (L("Mevcut formu incele", "Review the existing form"), L("Mevcut formu inceliyor", "Reviewing the existing form")),
                (L("Doğrulama şemasını yaz", "Write the validation schema"), L("Doğrulama şemasını yazıyor", "Writing the validation schema")),
                (L("Hata mesajlarını ekle", "Add error messages"), L("Hata mesajlarını ekliyor", "Adding error messages")),
                (L("Testleri çalıştır", "Run the tests"), L("Testleri çalıştırıyor", "Running the tests")),
            ]
            return tool("TodoWrite", ["todos": zip(items, states).map { ["content": $0.0.0, "activeForm": $0.0.1, "status": $0.1] }])
        }
        let steps: [(Double, () -> Void)] = [
            (0.0, { self.store.injectDemo(ev("UserPromptSubmit", ["prompt": L("Giriş sayfasına form doğrulaması ekle", "Add form validation to the login page")])) }),
            (1.8, { self.store.injectDemo(tool("Glob", ["pattern": "src/**/*Login*"])) }),
            (3.4, { self.store.injectDemo(tool("Read", ["file_path": "/x/src/LoginForm.tsx"])) }),
            (5.2, { self.store.injectDemo(todos(["in_progress", "pending", "pending", "pending"])) }),
            (7.0, { self.store.injectDemo(todos(["completed", "in_progress", "pending", "pending"])) }),
            (7.4, { self.store.injectDemo(tool("Write", ["file_path": "/x/src/validation.ts"])) }),
            (9.6, { self.store.injectDemo(todos(["completed", "completed", "in_progress", "pending"])) }),
            (10.0, { self.store.injectDemo(tool("Edit", ["file_path": "/x/src/LoginForm.tsx"])) }),
            (12.5, { self.store.injectDemo(todos(["completed", "completed", "completed", "in_progress"])) }),
            (13.0, { self.store.injectDemoPermission(sessionId: sid) }),
            (21.0, { self.store.resolveAll(sessionId: sid, .allow) }),
            (21.2, { self.store.injectDemo(tool("Bash", ["command": "npm test", "description": L("Testleri çalıştırıyor", "Running the tests")])) }),
            (24.0, { self.store.injectDemo(todos(["completed", "completed", "completed", "completed"])) }),
            (25.0, { self.store.injectDemo(ev("Stop", ["last_assistant_message": L("**LoginForm.tsx** ve **validation.ts** güncellendi: e-posta + şifre doğrulaması eklendi, tüm testler geçti.", "Updated **LoginForm.tsx** and **validation.ts**: added email and password validation, all tests pass.")])) }),
        ]
        for (t, f) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { f() }
        }
    }
}

if CommandLine.arguments.contains("--install-hooks") || CommandLine.arguments.contains("--uninstall-hooks") {
    do {
        if CommandLine.arguments.contains("--install-hooks") { try HookInstaller.install() } else { try HookInstaller.uninstall() }
        print("ok: \(HookInstaller.settingsURL.path)")
        exit(0)
    } catch {
        print("error: \(error.localizedDescription)")
        exit(1)
    }
}

if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    MainActor.assumeIsolated { Snapshot.run(outDir: CommandLine.arguments[i + 1]) }
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--icon"), i + 1 < CommandLine.arguments.count {
    MainActor.assumeIsolated { EmberbitArt.writeIcon(outDir: CommandLine.arguments[i + 1]) }
    exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--mascot-sheet"), i + 1 < CommandLine.arguments.count {
    MainActor.assumeIsolated { EmberbitArt.writeSheet(outDir: CommandLine.arguments[i + 1]) }
    exit(0)
}

LegacyMigration.run()
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
