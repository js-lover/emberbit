import Foundation

/// Subagents (Task / Agent tool calls) currently running in one session.
struct ActiveSubagent: Equatable, Identifiable {
    let id: String          // tool_use_id (or a generated id)
    let description: String
    let type: String        // subagent_type
    let startedAt: Date

    var label: String {
        switch (description.isEmpty, type.isEmpty) {
        case (false, false): return "\(description) (\(type))"
        case (false, true): return description
        case (true, false): return type
        default: return L("Alt ajan", "Subagent")
        }
    }
}

struct SubagentTracker: Equatable {
    static let staleAfter: TimeInterval = 10 * 60
    private(set) var active: [ActiveSubagent] = []

    var count: Int { active.count }

    static func isAgentTool(_ name: String?) -> Bool { name == "Task" || name == "Agent" }

    /// Feeds one hook event. Returns true when the list changed.
    @discardableResult
    mutating func apply(event name: String, json: [String: Any], now: Date = Date()) -> Bool {
        let before = active
        switch name {
        case "PreToolUse":
            guard Self.isAgentTool(json["tool_name"] as? String) else { break }
            let input = json["tool_input"] as? [String: Any] ?? [:]
            let id = json["tool_use_id"] as? String ?? UUID().uuidString
            if !active.contains(where: { $0.id == id }) {
                active.append(ActiveSubagent(id: id,
                                             description: (input["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                             type: input["subagent_type"] as? String ?? "",
                                             startedAt: now))
            }
        case "PostToolUse", "PostToolUseFailure":
            guard Self.isAgentTool(json["tool_name"] as? String) else { break }
            if let id = json["tool_use_id"] as? String, let i = active.firstIndex(where: { $0.id == id }) {
                active.remove(at: i)
            } else if json["tool_use_id"] == nil, !active.isEmpty {
                active.removeFirst()
            }
        case "SubagentStop":
            // No tool_use_id here: prefer one with the same agent type, else the oldest.
            let type = json["agent_type"] as? String ?? json["subagent_type"] as? String
            if let type, let i = active.firstIndex(where: { $0.type == type }) { active.remove(at: i) }
            else if !active.isEmpty { active.removeFirst() }
        case "Stop", "SessionEnd", "UserPromptSubmit":
            active = []
        default:
            break
        }
        return active != before
    }

    func hasStale(now: Date = Date()) -> Bool {
        active.contains { now.timeIntervalSince($0.startedAt) > Self.staleAfter }
    }

    mutating func pruneStale(now: Date = Date()) {
        active.removeAll { now.timeIntervalSince($0.startedAt) > Self.staleAfter }
    }
}
