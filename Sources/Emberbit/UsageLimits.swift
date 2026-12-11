import Foundation
import SwiftUI

/// Claude plan usage (5-hour and 7-day windows), read with the Claude Code login already in the Keychain.
/// Opt-in: the token is read on demand via /usr/bin/security, sent only to api.anthropic.com, never stored or logged.
@MainActor
final class UsageLimits: ObservableObject {
    static let shared = UsageLimits()

    struct Window: Equatable {
        var percent: Double
        var resetsAt: Date?
    }

    @Published private(set) var fiveHour: Window?
    @Published private(set) var sevenDay: Window?
    @Published private(set) var error: String?
    @Published private(set) var updatedAt: Date?

    @AppStorage("showPlanLimits") var enabled = false

    private var timer: Timer?
    private var inFlight = false
    private var lastAttempt: Date?

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    /// Throttled to once a minute unless `force`.
    func refresh(force: Bool = false) {
        guard enabled, !inFlight else {
            if !enabled { fiveHour = nil; sevenDay = nil; error = nil; updatedAt = nil }
            return
        }
        if !force, let last = lastAttempt, Date().timeIntervalSince(last) < 60 { return }
        if SystemState.shared.away && !force { return }
        inFlight = true
        lastAttempt = Date()
        Task.detached(priority: .utility) {
            let result = await Self.fetch()
            await MainActor.run {
                self.inFlight = false
                switch result {
                case .success(let (five, seven)):
                    self.fiveHour = five
                    self.sevenDay = seven
                    self.error = nil
                    self.updatedAt = Date()
                case .failure(let e):
                    self.error = e.message
                }
            }
        }
    }

    func debugSet(five: Window?, seven: Window?) { fiveHour = five; sevenDay = seven; error = nil }

    struct Failure: Error { let message: String }

    nonisolated static func fetch() async -> Result<(Window?, Window?), Failure> {
        let token: String
        switch readToken() {
        case .success(let t): token = t
        case .failure(let f): return .failure(f)
        }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.timeoutInterval = 10
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Emberbit", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            switch code {
            case 200:
                let parsed = parse(data)
                if parsed.0 == nil && parsed.1 == nil { return .failure(Failure(message: L("Beklenmeyen yanıt", "Unexpected response"))) }
                return .success(parsed)
            case 401, 403: return .failure(Failure(message: L("Oturum geçersiz — Claude Code'a yeniden giriş yap", "Session invalid — log in to Claude Code again")))
            case 429: return .failure(Failure(message: L("Çok sık soruldu, biraz sonra", "Asked too often, try again later")))
            default: return .failure(Failure(message: "HTTP \(code)"))
            }
        } catch {
            return .failure(Failure(message: L("Bağlantı yok", "No connection")))
        }
    }

    /// Claude Code keeps its OAuth login under the generic password "Claude Code-credentials".
    nonisolated static func readToken() -> Result<String, Failure> {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return .failure(Failure(message: L("Keychain okunamadı", "Couldn't read the Keychain"))) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return .failure(Failure(message: L("Claude Code girişi bulunamadı", "Claude Code login not found"))) }
        return token(fromCredentials: data)
    }

    nonisolated static func token(fromCredentials data: Data, now: Date = Date()) -> Result<String, Failure> {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = obj["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else {
            return .failure(Failure(message: L("Claude aboneliğiyle giriş yapılmamış", "Not logged in with a Claude subscription")))
        }
        if let ms = oauth["expiresAt"] as? Double, Date(timeIntervalSince1970: ms / 1000) < now {
            return .failure(Failure(message: L("Oturum süresi dolmuş — Claude Code kullanınca yenilenir", "Session expired — refreshes when you use Claude Code")))
        }
        return .success(token)
    }

    nonisolated static func parse(_ data: Data) -> (Window?, Window?) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return (nil, nil) }
        func window(_ key: String) -> Window? {
            guard let w = obj[key] as? [String: Any], let u = (w["utilization"] as? NSNumber)?.doubleValue else { return nil }
            return Window(percent: u, resetsAt: (w["resets_at"] as? String).flatMap(date))
        }
        return (window("five_hour"), window("seven_day"))
    }

    nonisolated static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// "2 sa 14 dk", "3 gün", "5 dk".
    nonisolated static func until(_ date: Date?, now: Date = Date()) -> String? {
        guard let date else { return nil }
        let s = max(0, Int(date.timeIntervalSince(now)))
        if s >= 86_400 * 2 { return L("\(s / 86_400) gün", "\(s / 86_400) days") }
        if s >= 3600 { return L("\(s / 3600) sa \(s / 60 % 60) dk", "\(s / 3600) h \(s / 60 % 60) min") }
        return L("\(max(1, s / 60)) dk", "\(max(1, s / 60)) min")
    }

    static func color(_ percent: Double) -> Color {
        percent >= 90 ? Color(red: 1, green: 0.42, blue: 0.40) : percent >= 70 ? Palette.orangeLight : Palette.text2
    }

    /// Show Claude plan usage only when enabled, loaded, and the focused session uses Claude (or idle).
    nonisolated static func shouldShowChip(enabled: Bool, hasData: Bool, agent: AgentKind?) -> Bool {
        enabled && hasData && (agent ?? .claude).hasPlanLimits
    }

    var hasData: Bool { fiveHour != nil || sevenDay != nil }

    var tooltip: String {
        var lines: [String] = []
        if hasData {
            lines.append(L("Claude plan limitleri", "Claude plan limits"))
        }
        if let f = fiveHour {
            lines.append(L("5 saatlik: %\(Int(f.percent.rounded()))", "5-hour: \(Int(f.percent.rounded()))%") + (Self.until(f.resetsAt).map { L(" · \($0) sonra sıfırlanır", " · resets in \($0)") } ?? ""))
        }
        if let s = sevenDay {
            lines.append(L("7 günlük: %\(Int(s.percent.rounded()))", "7-day: \(Int(s.percent.rounded()))%") + (Self.until(s.resetsAt).map { L(" · \($0) sonra sıfırlanır", " · resets in \($0)") } ?? ""))
        }
        if let error { lines.append(error) }
        return lines.joined(separator: "\n")
    }
}

/// "5s %23  7g %41" chip for the expanded island's top bar (Claude plan limits).
struct UsageChip: View {
    @ObservedObject var limits = UsageLimits.shared

    var body: some View {
        HStack(spacing: 6) {
            if let f = limits.fiveHour { item(L("5s", "5h"), f.percent) }
            if let s = limits.sevenDay { item(L("7g", "7d"), s.percent) }
        }
        .fixedSize()
        .help(limits.tooltip)
    }

    private func item(_ label: String, _ p: Double) -> some View {
        HStack(spacing: 2) {
            Text(label).foregroundStyle(Palette.text3)
            Text(L("%\(Int(p.rounded()))", "\(Int(p.rounded()))%")).foregroundStyle(UsageLimits.color(p)).monospacedDigit()
        }
        .font(.system(size: 10.5, weight: .bold, design: .rounded))
    }
}
