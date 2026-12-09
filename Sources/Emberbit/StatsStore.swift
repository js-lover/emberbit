import Foundation
import SwiftUI

/// Per-day usage stats, persisted to ~/Library/Application Support/Emberbit/stats.json.
struct DayStats: Codable, Equatable {
    var tasks = 0
    var seconds: Double = 0
    var interrupted = 0
    var approved = 0
    var denied = 0
    var questions = 0
    var tools: [String: Int] = [:]
    var projects: [String: Int] = [:]
    // Token usage from transcripts (added later: decoded with defaults so old stats.json still loads).
    var tokensIn = 0
    var tokensOut = 0
    var tokensCacheWrite = 0
    var tokensCacheRead = 0
    /// Estimated API cost in USD (list prices; subscription users don't pay per token).
    var costUSD: Double = 0

    var tokensTotal: Int { tokensIn + tokensOut + tokensCacheWrite + tokensCacheRead }
}

extension DayStats {
    private enum CodingKeys: String, CodingKey {
        case tasks, seconds, interrupted, approved, denied, questions, tools, projects
        case tokensIn, tokensOut, tokensCacheWrite, tokensCacheRead, costUSD
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        tasks = try c.decodeIfPresent(Int.self, forKey: .tasks) ?? 0
        seconds = try c.decodeIfPresent(Double.self, forKey: .seconds) ?? 0
        interrupted = try c.decodeIfPresent(Int.self, forKey: .interrupted) ?? 0
        approved = try c.decodeIfPresent(Int.self, forKey: .approved) ?? 0
        denied = try c.decodeIfPresent(Int.self, forKey: .denied) ?? 0
        questions = try c.decodeIfPresent(Int.self, forKey: .questions) ?? 0
        tools = try c.decodeIfPresent([String: Int].self, forKey: .tools) ?? [:]
        projects = try c.decodeIfPresent([String: Int].self, forKey: .projects) ?? [:]
        tokensIn = try c.decodeIfPresent(Int.self, forKey: .tokensIn) ?? 0
        tokensOut = try c.decodeIfPresent(Int.self, forKey: .tokensOut) ?? 0
        tokensCacheWrite = try c.decodeIfPresent(Int.self, forKey: .tokensCacheWrite) ?? 0
        tokensCacheRead = try c.decodeIfPresent(Int.self, forKey: .tokensCacheRead) ?? 0
        costUSD = try c.decodeIfPresent(Double.self, forKey: .costUSD) ?? 0
    }
}

@MainActor
final class StatsStore: ObservableObject {
    @Published private(set) var days: [String: DayStats] = [:]

    private let url: URL
    private var saveWork: DispatchWorkItem?

    static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init(url: URL? = nil) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Emberbit", isDirectory: true)
        let override = ProcessInfo.processInfo.environment["EMBERBIT_STATS_PATH"].map { URL(fileURLWithPath: $0) }
        self.url = url ?? override ?? dir.appendingPathComponent("stats.json")
        if let data = try? Data(contentsOf: self.url),
           let decoded = try? JSONDecoder().decode([String: DayStats].self, from: data) {
            days = decoded
        }
    }

    static func key(_ date: Date = Date()) -> String { keyFormatter.string(from: date) }

    var today: DayStats { days[Self.key()] ?? DayStats() }

    /// Last `n` days, oldest first, including empty days.
    func lastDays(_ n: Int) -> [(date: Date, stats: DayStats)] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        return (0..<n).reversed().compactMap { offset in
            guard let d = cal.date(byAdding: .day, value: -offset, to: start) else { return nil }
            return (d, days[Self.key(d)] ?? DayStats())
        }
    }

    func topTools(days n: Int, limit: Int = 6) -> [(String, Int)] {
        var total: [String: Int] = [:]
        for (_, s) in lastDays(n) { for (k, v) in s.tools { total[k, default: 0] += v } }
        return total.sorted { $0.value > $1.value }.prefix(limit).map { ($0.key, $0.value) }
    }

    // MARK: Recording

    private func mutate(_ f: (inout DayStats) -> Void) {
        let k = Self.key()
        var s = days[k] ?? DayStats()
        f(&s)
        days[k] = s
        scheduleSave()
    }

    func recordTool(_ name: String) {
        // Collapse MCP tools to their server so the list stays readable.
        var n = name
        if n.hasPrefix("mcp__") { n = "mcp:" + (n.components(separatedBy: "__").dropFirst().first ?? "?") }
        mutate { $0.tools[n, default: 0] += 1 }
    }

    func recordTask(duration: TimeInterval?, project: String) {
        mutate {
            $0.tasks += 1
            if let d = duration, d > 0, d < 60 * 60 * 12 { $0.seconds += d }
            $0.projects[project, default: 0] += 1
        }
    }

    func recordInterrupt() { mutate { $0.interrupted += 1 } }
    func recordDecision(_ choice: PermissionChoice) {
        mutate {
            switch choice {
            case .allow, .allowAlways: $0.approved += 1
            case .deny: $0.denied += 1
            case .terminal: break
            }
        }
    }
    func recordQuestion() { mutate { $0.questions += 1 } }

    /// Token usage is bucketed by the transcript entry's own date.
    func recordTokens(on date: Date, input: Int, output: Int, cacheWrite: Int, cacheRead: Int, cost: Double) {
        let k = Self.key(date)
        var s = days[k] ?? DayStats()
        s.tokensIn += input; s.tokensOut += output
        s.tokensCacheWrite += cacheWrite; s.tokensCacheRead += cacheRead
        s.costUSD += cost
        days[k] = s
        scheduleSave()
    }

    /// Snapshot/demo helper.
    func debugSet(_ date: Date, _ stats: DayStats) { days[Self.key(date)] = stats }

    func reset() {
        days = [:]
        scheduleSave()
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let snapshot = days
        let url = self.url
        let w = DispatchWorkItem {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? enc.encode(snapshot) { try? data.write(to: url, options: .atomic) }
        }
        saveWork = w
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5, execute: w)
    }

    static func duration(_ secs: Double) -> String {
        let s = Int(secs)
        if s < 60 { return L("\(s) sn", "\(s) s") }
        if s < 3600 { return L("\(s / 60) dk", "\(s / 60) min") }
        return L("\(s / 3600) sa \(s / 60 % 60) dk", "\(s / 3600) h \(s / 60 % 60) min")
    }
}
