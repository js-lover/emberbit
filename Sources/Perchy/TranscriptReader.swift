import Foundation

/// One user prompt or assistant text reply taken from the transcript.
struct ChatTurn: Equatable, Identifiable {
    enum Role: Equatable { case user, assistant }
    let id: String
    let role: Role
    let text: String
}

/// Token usage of one assistant API message (deduped by message id).
struct UsageEntry: Equatable {
    let messageId: String
    let model: String
    let date: Date
    var input = 0
    var output = 0
    var cacheWrite = 0
    var cacheRead = 0
}

/// Incremental reader of a Claude Code transcript JSONL file.
///
/// Keeps the byte offset it has consumed so each call only parses newly appended lines.
/// A partial last line (no trailing newline yet) is kept back until it is complete.
/// When the file shrinks (truncated / replaced) the state is reset and the file is re-read.
final class TranscriptReader {
    /// Snapshot returned by `read()`: accumulated state plus usage that appeared since the previous read.
    struct Result {
        var interrupted = false
        var contextTokens: Int?
        var model: String?
        var turns: [ChatTurn] = []
        var newUsage: [UsageEntry] = []
    }

    let path: String
    /// Usage of entries timestamped before this date is not reported (avoids recounting old history
    /// after an app restart or for resumed sessions). Entries without a timestamp are reported
    /// unless they come from the very first read of the file.
    let countUsageSince: Date?
    /// On the first read of a big file only this many tail bytes are parsed.
    let initialTailBytes: UInt64
    let maxTurns: Int

    private(set) var offset: UInt64 = 0
    private var pending = Data()
    private var firstRead = true
    private var state = Result()
    private var seenUsageIds: Set<String> = []
    private var lastUsageId: String?

    init(path: String, countUsageSince: Date? = nil, initialTailBytes: UInt64 = 262_144, maxTurns: Int = 6) {
        self.path = path
        self.countUsageSince = countUsageSince
        self.initialTailBytes = initialTailBytes
        self.maxTurns = maxTurns
    }

    @discardableResult
    func read() -> Result {
        state.newUsage = []
        guard let fh = FileHandle(forReadingAtPath: path) else { return state }
        defer { try? fh.close() }
        guard let size = try? fh.seekToEnd() else { return state }

        if size < offset { reset() } // truncated / rotated
        var skipFirstLine = false
        if firstRead, offset == 0, size > initialTailBytes {
            offset = size - initialTailBytes
            skipFirstLine = true
        }
        guard size > offset else { firstRead = false; return state }
        try? fh.seek(toOffset: offset)
        let chunk = fh.readData(ofLength: Int(size - offset))
        offset += UInt64(chunk.count)

        var data = pending
        data.append(chunk)
        pending = Data()
        var lines = data.split(separator: 0x0A, omittingEmptySubsequences: false)
        // The last element is either empty (data ended with \n) or an incomplete line.
        if let last = lines.popLast(), !last.isEmpty { pending = Data(last) }
        if skipFirstLine, !lines.isEmpty { lines.removeFirst() }
        for line in lines where !line.isEmpty { consume(Data(line)) }
        // A last line without "\n" that is already a complete JSON object (e.g. the file's final line) counts too;
        // a cut-off line can never parse, so it stays pending.
        if !pending.isEmpty, (try? JSONSerialization.jsonObject(with: pending)) != nil {
            let line = pending
            pending = Data()
            consume(line)
        }
        firstRead = false
        return state
    }

    private func reset() {
        offset = 0
        pending = Data()
        state = Result()
        lastUsageId = nil
        // keep `seenUsageIds` so a rewritten file doesn't double count
    }

    private func consume(_ line: Data) {
        // Cheap prefilter: only user / assistant entries matter.
        guard line.range(of: Data("\"type\":\"assistant\"".utf8)) != nil
                || line.range(of: Data("\"type\":\"user\"".utf8)) != nil else { return }
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let type = obj["type"] as? String, type == "user" || type == "assistant" else { return }
        let msg = obj["message"] as? [String: Any] ?? [:]

        if type == "user" {
            state.interrupted = Self.isInterruptMarker(msg)
            if let text = Self.userText(obj) {
                appendTurn(ChatTurn(id: obj["uuid"] as? String ?? UUID().uuidString, role: .user, text: text))
            }
            return
        }

        state.interrupted = false
        if let m = msg["model"] as? String, !m.isEmpty, m != "<synthetic>" { state.model = m }
        if let u = msg["usage"] as? [String: Any] {
            func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
            let ctx = n("input_tokens") + n("cache_creation_input_tokens") + n("cache_read_input_tokens")
            if ctx > 0 { state.contextTokens = ctx }
            recordUsage(obj: obj, msg: msg, input: n("input_tokens"), output: n("output_tokens"),
                        cacheWrite: n("cache_creation_input_tokens"), cacheRead: n("cache_read_input_tokens"))
        }
        if let text = Self.assistantText(msg) {
            let mid = msg["id"] as? String
            // Claude Code writes one line per content block: merge text blocks of the same message.
            if let mid, let last = state.turns.last, last.role == .assistant, last.id == mid {
                state.turns[state.turns.count - 1] = ChatTurn(id: mid, role: .assistant, text: last.text + "\n\n" + text)
            } else {
                appendTurn(ChatTurn(id: mid ?? obj["uuid"] as? String ?? UUID().uuidString, role: .assistant, text: text))
            }
        }
    }

    private func appendTurn(_ t: ChatTurn) {
        state.turns.append(t)
        if state.turns.count > maxTurns { state.turns.removeFirst(state.turns.count - maxTurns) }
    }

    private func recordUsage(obj: [String: Any], msg: [String: Any], input: Int, output: Int, cacheWrite: Int, cacheRead: Int) {
        guard let id = (msg["id"] as? String) ?? (obj["requestId"] as? String) else { return }
        guard !seenUsageIds.contains(id) else {
            // Same message repeated (one line per content block): output_tokens may grow, keep the max.
            if id == lastUsageId, let i = state.newUsage.lastIndex(where: { $0.messageId == id }), output > state.newUsage[i].output {
                state.newUsage[i].output = output
            }
            return
        }
        seenUsageIds.insert(id)
        lastUsageId = id
        let date = (obj["timestamp"] as? String).flatMap(Self.parseDate)
        if let since = countUsageSince {
            if let date { if date < since { return } } else if firstRead { return }
        } else if firstRead {
            return
        }
        let model = msg["model"] as? String ?? ""
        guard model != "<synthetic>", input + output + cacheWrite + cacheRead > 0 else { return }
        state.newUsage.append(UsageEntry(messageId: id, model: model, date: date ?? Date(),
                                         input: input, output: output, cacheWrite: cacheWrite, cacheRead: cacheRead))
    }

    // MARK: Parsing helpers

    nonisolated(unsafe) private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let iso = ISO8601DateFormatter()

    static func parseDate(_ s: String) -> Date? { isoFrac.date(from: s) ?? iso.date(from: s) }

    static func isInterruptMarker(_ msg: [String: Any]) -> Bool {
        if let s = msg["content"] as? String { return s.hasPrefix("[Request interrupted by user") }
        let blocks = msg["content"] as? [[String: Any]] ?? []
        return blocks.contains { ($0["text"] as? String)?.hasPrefix("[Request interrupted by user") ?? false }
    }

    static let wrapperPrefixes = ["<command-name>", "<command-message>", "<command-args>", "<local-command-stdout>",
                                  "<local-command-stderr>", "<local-command-caveat>", "<system-reminder>",
                                  "<bash-input>", "<bash-stdout>", "<bash-stderr>", "<user-prompt-submit-hook>",
                                  "[Request interrupted by user", "Caveat:"]

    /// Plain text of a real user prompt, nil for tool results, meta lines and command wrappers.
    static func userText(_ obj: [String: Any]) -> String? {
        if obj["isMeta"] as? Bool == true || obj["isCompactSummary"] as? Bool == true { return nil }
        if obj["toolUseResult"] != nil { return nil }
        let msg = obj["message"] as? [String: Any] ?? [:]
        if let role = msg["role"] as? String, role != "user" { return nil }
        var parts: [String] = []
        if let s = msg["content"] as? String {
            parts = [s]
        } else if let blocks = msg["content"] as? [[String: Any]] {
            if blocks.contains(where: { $0["type"] as? String == "tool_result" }) { return nil }
            parts = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
        }
        let kept = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { p in !p.isEmpty && !wrapperPrefixes.contains { p.hasPrefix($0) } }
        let text = kept.joined(separator: "\n")
        return text.isEmpty ? nil : text
    }

    /// Joined `text` blocks of an assistant message (tool_use / thinking skipped).
    static func assistantText(_ msg: [String: Any]) -> String? {
        var parts: [String] = []
        if let s = msg["content"] as? String { parts = [s] }
        else if let blocks = msg["content"] as? [[String: Any]] {
            parts = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
        }
        let text = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        if text.isEmpty || text == "(no content)" || text.hasPrefix("[Request interrupted") { return nil }
        return text
    }
}

/// Reader cache keyed by transcript path (one per session transcript).
@MainActor
final class TranscriptReaders {
    private var readers: [String: TranscriptReader] = [:]

    func read(_ path: String, countUsageSince: Date?) -> TranscriptReader.Result {
        let r = readers[path] ?? TranscriptReader(path: path, countUsageSince: countUsageSince)
        readers[path] = r
        return r.read()
    }

    /// Drops readers whose path is no longer used by any session.
    func retain(_ paths: Set<String>) {
        for k in readers.keys where !paths.contains(k) { readers[k] = nil }
    }
}
