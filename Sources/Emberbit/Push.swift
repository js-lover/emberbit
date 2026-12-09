import CoreGraphics
import Foundation
import SwiftUI

/// Phone push via ntfy (ntfy.sh or a self-hosted server). Outbound only, nothing is read back.
enum PushKind: String, CaseIterable {
    case permission, question, done

    var defaultsKey: String { "pushOn_\(rawValue)" }
    var label: String {
        switch self {
        case .permission: return L("İzin bekleyince", "Waiting for permission")
        case .question: return L("Soru sorunca", "Asking a question")
        case .done: return L("Görev bitince", "Task finished")
        }
    }
}

struct PushMessage: Equatable {
    var topic: String
    var title: String
    var message: String
    var tags: [String]
    var priority: Int

    /// ntfy JSON publish body (POST to the server root).
    var json: [String: Any] {
        ["topic": topic, "title": title, "message": message, "tags": tags, "priority": priority]
    }
}

struct PushConfig: Equatable {
    var enabled = false
    var server = "https://ntfy.sh"
    var topic = ""
    var token = ""
    var onlyAway = true
    var idleMinutes = 3
    var sendInQuiet = false
    var hideDetail = false
    var kinds: Set<PushKind> = Set(PushKind.allCases)

    enum Keys {
        static let enabled = "pushOn", server = "pushServer", topic = "pushTopic", token = "pushToken"
        static let onlyAway = "pushOnlyAway", idle = "pushIdleMinutes", quiet = "pushInQuiet", hide = "pushHideDetail"
    }

    static func load(_ d: UserDefaults = .standard) -> PushConfig {
        var c = PushConfig()
        c.enabled = d.bool(forKey: Keys.enabled)
        c.server = d.string(forKey: Keys.server) ?? c.server
        c.topic = d.string(forKey: Keys.topic) ?? ""
        c.token = d.string(forKey: Keys.token) ?? ""
        c.onlyAway = d.object(forKey: Keys.onlyAway) as? Bool ?? true
        c.idleMinutes = d.object(forKey: Keys.idle) as? Int ?? 3
        c.sendInQuiet = d.bool(forKey: Keys.quiet)
        c.hideDetail = d.bool(forKey: Keys.hide)
        c.kinds = Set(PushKind.allCases.filter { d.object(forKey: $0.defaultsKey) as? Bool ?? true })
        return c
    }
}

@MainActor
final class Push {
    static let shared = Push()

    typealias Transport = (URLRequest, @escaping @Sendable (Result<Int, Error>) -> Void) -> Void

    /// Seams for tests.
    var config: () -> PushConfig = { PushConfig.load() }
    var transport: Transport = Push.urlSession
    var now: () -> Date = Date.init
    var isAway: () -> Bool = { SystemState.shared.away }
    var idleSeconds: () -> Double = {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
    var isQuiet: () -> Bool = { Quiet.quietHoursNow }

    nonisolated static let dedupeWindow: TimeInterval = 30
    nonisolated static let detailLimit = 120
    private var lastSent: [String: Date] = [:]

    // MARK: Pure helpers

    static func randomTopic() -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        var rng = SystemRandomNumberGenerator()
        return "emberbit-" + String((0..<16).map { _ in chars.randomElement(using: &rng)! })
    }

    static func truncate(_ s: String, _ limit: Int = detailLimit) -> String {
        let one = s.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return one.count > limit ? String(one.prefix(limit - 1)) + "…" : one
    }

    static func buildMessage(kind: PushKind, project: String, tool: String, detail: String,
                             hideDetail: Bool, topic: String) -> PushMessage {
        let title = project.isEmpty ? "Claude Code" : project
        let short = hideDetail ? "" : truncate(detail)
        switch kind {
        case .permission:
            let head = tool.isEmpty ? L("İzin istiyor", "Needs permission") : L("İzin istiyor · \(tool)", "Needs permission · \(tool)")
            return PushMessage(topic: topic, title: title, message: short.isEmpty ? head : "\(head)\n\(short)",
                               tags: ["lock"], priority: 4)
        case .question:
            let head = L("Sana bir soru soruyor", "Has a question for you")
            return PushMessage(topic: topic, title: title, message: short.isEmpty ? head : "\(head)\n\(short)",
                               tags: ["question"], priority: 4)
        case .done:
            return PushMessage(topic: topic, title: title, message: short.isEmpty ? L("Görev tamamlandı", "Task completed") : short,
                               tags: ["white_check_mark"], priority: 3)
        }
    }

    /// "Only when I'm away": screen locked/asleep, or no input for `idleMinutes`.
    static func userAway(onlyAway: Bool, away: Bool, idleSeconds: Double, idleMinutes: Int) -> Bool {
        !onlyAway || away || idleSeconds > Double(idleMinutes * 60)
    }

    static func serverURL(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = "https://ntfy.sh" }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", url.host != nil else { return nil }
        return url
    }

    static func makeRequest(_ msg: PushMessage, config: PushConfig) -> URLRequest? {
        guard let url = serverURL(config.server),
              let body = try? JSONSerialization.data(withJSONObject: msg.json) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let token = config.token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return req
    }

    // MARK: Sending

    /// Returns true when a request was handed to the transport.
    @discardableResult
    func notify(_ kind: PushKind, sid: String, project: String, tool: String = "", detail: String = "") -> Bool {
        guard !sid.hasPrefix("demo-") else { return false }
        let c = config()
        let topic = c.topic.trimmingCharacters(in: .whitespaces)
        guard c.enabled, !topic.isEmpty, c.kinds.contains(kind) else { return false }
        guard c.sendInQuiet || !isQuiet() else { return false }
        guard Self.userAway(onlyAway: c.onlyAway, away: c.onlyAway && isAway(),
                            idleSeconds: c.onlyAway ? idleSeconds() : 0, idleMinutes: c.idleMinutes) else { return false }

        let key = "\(sid)|\(kind.rawValue)"
        let t = now()
        if let last = lastSent[key], t.timeIntervalSince(last) < Self.dedupeWindow { return false }
        lastSent = lastSent.filter { t.timeIntervalSince($0.value) < Self.dedupeWindow }

        let msg = Self.buildMessage(kind: kind, project: project, tool: tool, detail: detail,
                                    hideDetail: c.hideDetail, topic: topic)
        guard let req = Self.makeRequest(msg, config: c) else { return false }
        lastSent[key] = t
        transport(req) { _ in }
        return true
    }

    /// Settings "Test gönder": ignores the away / quiet / kind filters.
    func sendTest(completion: @escaping @MainActor (String) -> Void) {
        let c = config()
        let topic = c.topic.trimmingCharacters(in: .whitespaces)
        guard !topic.isEmpty else { completion(L("Konu boş", "Topic is empty")); return }
        let msg = PushMessage(topic: topic, title: "Emberbit", message: L("Test bildirimi — bağlantı çalışıyor.", "Test notification — the connection works."),
                              tags: ["crab"], priority: 3)
        guard let req = Self.makeRequest(msg, config: c) else { completion(L("Sunucu adresi geçersiz", "Invalid server address")); return }
        transport(req) { result in
            let text: String
            switch result {
            case .success(let code): text = (200..<300).contains(code) ? L("Gönderildi ✓", "Sent ✓") : L("Sunucu hatası: HTTP \(code)", "Server error: HTTP \(code)")
            case .failure(let e): text = L("Hata: \(e.localizedDescription)", "Error: \(e.localizedDescription)")
            }
            Task { @MainActor in completion(text) }
        }
    }

    nonisolated static func urlSession(_ req: URLRequest, _ done: @escaping @Sendable (Result<Int, Error>) -> Void) {
        URLSession.shared.dataTask(with: req) { _, resp, err in
            if let err { done(.failure(err)) } else { done(.success((resp as? HTTPURLResponse)?.statusCode ?? 0)) }
        }.resume()
    }
}

struct PushSettingsSection: View {
    @AppStorage(PushConfig.Keys.enabled) private var on = false
    @AppStorage(PushConfig.Keys.server) private var server = "https://ntfy.sh"
    @AppStorage(PushConfig.Keys.topic) private var topic = ""
    @AppStorage(PushConfig.Keys.token) private var token = ""
    @AppStorage(PushConfig.Keys.onlyAway) private var onlyAway = true
    @AppStorage(PushConfig.Keys.idle) private var idleMinutes = 3
    @AppStorage(PushConfig.Keys.quiet) private var inQuiet = false
    @AppStorage(PushConfig.Keys.hide) private var hideDetail = false
    @AppStorage(PushKind.permission.defaultsKey) private var onPermission = true
    @AppStorage(PushKind.question.defaultsKey) private var onQuestion = true
    @AppStorage(PushKind.done.defaultsKey) private var onDone = true
    @State private var testResult: String?
    @State private var testing = false

    var body: some View {
        Section(L("Telefona bildirim", "Phone notifications")) {
            Toggle(L("ntfy ile telefona bildirim gönder", "Send phone notifications via ntfy"), isOn: $on)
                .onChange(of: on) { _, v in if v && topic.isEmpty { topic = Push.randomTopic() } }
            if on {
                TextField(L("Sunucu", "Server"), text: $server)
                LabeledContent(L("Konu (topic)", "Topic")) {
                    HStack {
                        TextField("", text: $topic).labelsHidden().font(.system(.body, design: .monospaced))
                        Button { topic = Push.randomTopic() } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                            .buttonStyle(.borderless).help(L("Yeni rastgele konu üret", "Generate a new random topic"))
                    }
                }
                Text(L("Telefonda ntfy uygulamasında bu konuya abone ol. Konuyu bilen herkes mesajları okuyabilir — tahmin edilemez tut.", "Subscribe to this topic in the ntfy app on your phone. Anyone who knows the topic can read the messages — keep it unguessable."))
                    .font(.caption).foregroundStyle(.secondary)
                SecureField(L("Erişim jetonu (isteğe bağlı, düz metin saklanır)", "Access token (optional, stored as plain text)"), text: $token)
                Toggle(PushKind.permission.label, isOn: $onPermission)
                Toggle(PushKind.question.label, isOn: $onQuestion)
                Toggle(PushKind.done.label, isOn: $onDone)
                Toggle(L("Yalnızca uzaktayken", "Only when I'm away"), isOn: $onlyAway)
                if onlyAway {
                    Picker(L("Şu kadar hareketsizsem", "When idle for"), selection: $idleMinutes) {
                        ForEach([1, 3, 5, 10], id: \.self) { Text(L("\($0) dk", "\($0) min")).tag($0) }
                    }
                }
                Toggle(L("Sessiz saatlerde de gönder", "Send during quiet hours too"), isOn: $inQuiet)
                Toggle(L("Komut detayını gönderme", "Don't send command details"), isOn: $hideDetail)
                HStack {
                    Button(L("Test gönder", "Send test")) {
                        testing = true
                        testResult = nil
                        Push.shared.sendTest { r in testResult = r; testing = false }
                    }
                    .disabled(testing || topic.isEmpty)
                    if testing { ProgressView().controlSize(.small) }
                    if let testResult { Text(testResult).font(.callout).foregroundStyle(.secondary) }
                }
            }
        }
    }
}
