import AppKit
import SwiftUI

/// Renders island states to PNG files for visual checks: `Emberbit --snapshot <dir>`.
@MainActor
enum Snapshot {
    static func run(outDir: String) {
        _ = NSApplication.shared
        let base: [String: Any] = ["session_id": "s1", "cwd": "/Users/me/projects/web-app"]
        func ev(_ store: SessionStore, _ name: String, _ extra: [String: Any] = [:]) {
            var d = base; d["hook_event_name"] = name; d.merge(extra) { $1 }
            store.handle(event: d, termApp: "com.apple.Terminal", tty: "ttys001")
        }
        let geos: [(String, NotchGeometry)] = [
            ("notch", NotchGeometry(hasNotch: true, notchWidth: 185, notchHeight: 32, screenFrame: .zero)),
            ("nonotch", NotchGeometry(hasNotch: false, notchWidth: 0, notchHeight: 30, screenFrame: .zero)),
        ]
        // Narrow / asymmetric wings (menus close to the notch)
        for (name, l, r) in [("narrow-40-40", 40.0, 40.0), ("narrow-90-70", 90.0, 70.0)] {
            let store = SessionStore(); store.soundsOn = false
            ev(store, "UserPromptSubmit", ["prompt": "x"])
            ev(store, "PreToolUse", ["tool_name": "Edit", "tool_input": ["file_path": "/a/b.ts"]])
            let ctl = NotchController(store: store)
            ctl.debugSet(mode: .compact, geo: geos[0].1)
            ctl.debugSetWings(CGFloat(l), CGFloat(r))
            let r2 = ImageRenderer(content: IslandRoot(ctl: ctl, store: store).frame(width: 640, height: 50, alignment: .top).background(Color(white: 0.85)))
            r2.scale = 2
            if let img = r2.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("\(name).png"))
            }
        }

        do { // new-chat composer, rendered in a real (offscreen) window so menus / text fields draw
            let store = SessionStore(); store.soundsOn = false
            ev(store, "UserPromptSubmit", ["prompt": "testleri çalıştır"])
            let ctl = NotchController(store: store)
            ctl.debugSet(mode: .expanded, geo: geos[0].1)
            ctl.debugSetComposing(true)
            let host = NSHostingView(rootView: IslandRoot(ctl: ctl, store: store))
            let win = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 640, height: 420), styleMask: [.borderless], backing: .buffered, defer: false)
            win.contentView = host
            win.backgroundColor = .gray
            win.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("composer.png"))
            }
            win.orderOut(nil)
        }

        do { // reply box with image attachments
            let store = SessionStore(); store.soundsOn = false
            ev(store, "UserPromptSubmit", ["prompt": "Tasarımı düzelt"])
            ev(store, "Stop")
            let ctl = NotchController(store: store)
            ctl.debugSet(mode: .expanded, geo: geos[0].1)
            let shot = NSImage(size: NSSize(width: 60, height: 40), flipped: false) { r in
                NSColor.systemIndigo.setFill(); r.fill(); NSColor.systemOrange.setFill()
                NSBezierPath(ovalIn: r.insetBy(dx: 18, dy: 8)).fill(); return true
            }
            ctl.addAttachments([ImageAttachments.save(image: shot), ImageAttachments.save(image: shot)].compactMap { $0 })
            let r3 = ImageRenderer(content: IslandRoot(ctl: ctl, store: store).frame(width: 640, height: 330, alignment: .top).background(Color(white: 0.85)))
            r3.scale = 2
            if let img = r3.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("attachments.png"))
            }
            ctl.attachments.forEach { try? FileManager.default.removeItem(at: $0) }
        }

        let scenarios: [(String, IslandMode, (SessionStore) -> Void)] = [
            ("working", .compact, { s in
                ev(s, "UserPromptSubmit", ["prompt": "Giriş formuna doğrulama ekle"])
                ev(s, "PreToolUse", ["tool_name": "TodoWrite", "tool_input": ["todos": [
                    ["content": "Formu incele", "activeForm": "Formu inceliyor", "status": "completed"],
                    ["content": "Şemayı yaz", "activeForm": "Şemayı yazıyor", "status": "in_progress"],
                    ["content": "Testleri çalıştır", "activeForm": "Testleri çalıştırıyor", "status": "pending"]]]])
                ev(s, "PreToolUse", ["tool_name": "Edit", "tool_input": ["file_path": "/a/LoginForm.tsx"]])
            }),
            ("expanded-working", .expanded, { s in
                ev(s, "UserPromptSubmit", ["prompt": "Giriş formuna doğrulama ekle"])
                ev(s, "PreToolUse", ["tool_name": "TodoWrite", "tool_input": ["todos": [
                    ["content": "Formu incele", "activeForm": "Formu inceliyor", "status": "completed"],
                    ["content": "Şemayı yaz", "activeForm": "Şemayı yazıyor", "status": "in_progress"],
                    ["content": "Testleri çalıştır", "activeForm": "Testleri çalıştırıyor", "status": "pending"]]]])
                ev(s, "PreToolUse", ["tool_name": "Edit", "tool_input": ["file_path": "/a/LoginForm.tsx"]])
            }),
            ("expanded-permission", .expanded, { s in
                ev(s, "UserPromptSubmit", ["prompt": "Testleri çalıştır"])
                ev(s, "PreToolUse", ["tool_name": "Read", "tool_input": ["file_path": "/a/package.json"]])
                s.injectDemoPermission(sessionId: "s1")
            }),
            ("expanded-done", .expanded, { s in
                ev(s, "UserPromptSubmit", ["prompt": "README güncelle"])
                ev(s, "PreToolUse", ["tool_name": "Write", "tool_input": ["file_path": "/a/README.md"]])
                ev(s, "Stop")
            }),
            ("expanded-diff", .expanded, { s in
                ev(s, "UserPromptSubmit", ["prompt": "Doğrulamayı sıkılaştır"])
                s.handlePermission(json: ["session_id": "s1", "cwd": "/Users/me/projects/web-app", "tool_name": "Edit",
                    "tool_input": ["file_path": "/Users/me/projects/web-app/src/validation.ts",
                                   "old_string": "export const schema = z.object({\n  email: z.string(),\n  password: z.string(),\n})",
                                   "new_string": "export const schema = z.object({\n  email: z.string().email(),\n  password: z.string().min(8),\n})"]],
                    termApp: nil, reply: HookServer.Reply { _ in })
            }),
            ("expanded-summary", .expanded, { s in
                ev(s, "UserPromptSubmit", ["prompt": "README güncelle"])
                ev(s, "PreToolUse", ["tool_name": "Write", "tool_input": ["file_path": "/a/README.md"]])
                ev(s, "Stop", ["last_assistant_message": "README'yi güncelledim: **kurulum** adımları, demo komutu ve hook açıklaması eklendi. Testler geçiyor."])
            }),
            ("expanded-question", .expanded, { s in
                ev(s, "UserPromptSubmit", ["prompt": "Yeni sayfa tasarla"])
                s.handlePermission(json: ["session_id": "s1", "cwd": "/Users/me/projects/web-app", "tool_name": "AskUserQuestion",
                    "hook_event_name": "PreToolUse",
                    "tool_input": ["questions": [["question": "Hangi stil yönünde ilerleyelim?", "header": "Stil", "multiSelect": false,
                        "options": [["label": "Minimal", "description": "Bol boşluk, tek vurgu rengi"],
                                    ["label": "Oyunbaz", "description": "Canlı renkler, piksel detaylar"]]],
                        ["question": "Hangi bölümler olsun?", "header": "Bölüm", "multiSelect": true,
                         "options": [["label": "Hero", "description": ""], ["label": "Fiyatlar", "description": ""]]],
                        ["question": "Koyu tema?", "header": "Tema", "multiSelect": false,
                         "options": [["label": "Evet", "description": ""], ["label": "Hayır", "description": ""]]]]]],
                    termApp: nil, reply: HookServer.Reply { _ in })
            }),
            ("expanded-multi", .expanded, { s in
                ev(s, "UserPromptSubmit", ["prompt": "Giriş formuna doğrulama ekle"])
                ev(s, "PreToolUse", ["tool_name": "Edit", "tool_input": ["file_path": "/a/LoginForm.tsx"]])
                for (sid, cwd, prompt) in [("s2", "/Users/me/api", "Rate limit ekle"), ("s3", "/Users/me/docs", "README çevir")] {
                    s.handle(event: ["session_id": sid, "cwd": cwd, "hook_event_name": "UserPromptSubmit", "prompt": prompt], termApp: nil)
                }
                s.handle(event: ["session_id": "s3", "cwd": "/Users/me/docs", "hook_event_name": "Stop", "last_assistant_message": "README Türkçeye çevrildi."], termApp: nil)
                s.select("s2")
            }),
            ("expanded-empty", .expanded, { _ in }),
        ]
        // Stats window with sample data
        let tmp = URL(fileURLWithPath: outDir).appendingPathComponent("stats-sample.json")
        try? FileManager.default.removeItem(at: tmp)
        let st = StatsStore(url: tmp)
        for (i, n) in [3, 5, 2, 7, 4, 6, 8].enumerated() {
            let d = Calendar.current.date(byAdding: .day, value: i - 6, to: Date())!
            st.debugSet(d, DayStats(tasks: n, seconds: Double(n * 600), projects: [["web-app", "api", "emberbit"][i % 3]: n]))
        }
        for (t, n) in [("Edit", 40), ("Read", 55), ("Bash", 30), ("Grep", 18), ("Write", 9)] { for _ in 0..<n { st.recordTool(t) } }
        st.recordDecision(.allow); st.recordDecision(.deny); st.recordInterrupt()
        let host = NSHostingView(rootView: StatsView(stats: st))
        let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 600, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        win.appearance = NSAppearance(named: .aqua)
        win.backgroundColor = .windowBackgroundColor
        host.layoutSubtreeIfNeeded()
        let fit = host.fittingSize
        win.setContentSize(fit)
        host.frame = NSRect(origin: .zero, size: fit)
        win.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        if let rep = win.contentView?.superview.flatMap({ $0.bitmapImageRepForCachingDisplay(in: $0.bounds) }) ?? host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            (win.contentView?.superview ?? host).cacheDisplay(in: host.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("stats-window.png"))
            }
        }
        win.orderOut(nil)

        // Settings window (renders whatever is in the real defaults)
        do {
            let host = NSHostingView(rootView: SettingsView())
            let w = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 520, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
            w.contentView = host
            w.appearance = NSAppearance(named: .aqua)
            w.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("settings-window.png"))
            }
            w.orderOut(nil)
        }

        // Expanded island with plan limits in the top bar
        do {
            UsageLimits.shared.enabled = true
            UsageLimits.shared.debugSet(five: .init(percent: 23, resetsAt: Date().addingTimeInterval(8000)), seven: .init(percent: 91, resetsAt: nil))
            let store = SessionStore(); store.soundsOn = false
            ev(store, "UserPromptSubmit", ["prompt": "x"])
            let ctl = NotchController(store: store)
            ctl.debugSet(mode: .expanded, geo: geos[0].1)
            let r = ImageRenderer(content: IslandRoot(ctl: ctl, store: store).frame(width: 640, height: 200, alignment: .top).background(Color(white: 0.85)))
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("usage-chip.png"))
            }
            UsageLimits.shared.debugSet(five: nil, seven: nil)
            UsageLimits.shared.enabled = false
        }

        for (gname, geo) in geos {
            for (name, mode, setup) in scenarios {
                let store = SessionStore()
                store.soundsOn = false
                setup(store)
                let ctl = NotchController(store: store)
                ctl.debugSet(mode: mode, geo: geo)
                let view = IslandRoot(ctl: ctl, store: store)
                    .frame(width: 640, height: mode == .expanded ? 330 : 50, alignment: .top)
                    .background(Color(white: 0.85))
                let r = ImageRenderer(content: view)
                r.scale = 2
                if let img = r.nsImage, let tiff = img.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                    let url = URL(fileURLWithPath: outDir).appendingPathComponent("\(gname)-\(name).png")
                    try? png.write(to: url)
                    print("wrote \(url.path)")
                }
            }
        }
    }
}
