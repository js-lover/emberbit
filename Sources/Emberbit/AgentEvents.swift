import Foundation
import SwiftUI

/// Coding agents that can report to the notch. Hooks identify themselves with the
/// `X-Emberbit-Agent` header; Claude Code's hooks send none.
enum AgentKind: String, CaseIterable, Identifiable {
    case claude, codex, gemini
    var id: String { rawValue }

    init(header: String?) {
        self = AgentKind(rawValue: (header ?? "").trimmingCharacters(in: .whitespaces).lowercased()) ?? .claude
    }

    var title: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini"
        }
    }

    var tint: Color {
        switch self {
        case .claude: .orange
        case .codex: Color(red: 0.45, green: 0.75, blue: 0.65)
        case .gemini: Color(red: 0.45, green: 0.6, blue: 1.0)
        }
    }
}

/// Maps Codex / Gemini hook payloads to the Claude Code hook shape that `SessionStore.handle`
/// understands (hook_event_name, session_id, cwd, tool_name, tool_input, transcript_path, …)
/// and tags them with `agent`.
enum AgentEvents {
    static func normalize(_ json: [String: Any], agent header: String?) -> [String: Any] {
        switch AgentKind(header: header) {
        case .claude: return json
        case .codex: return codex(json)
        case .gemini: return gemini(json)
        }
    }

    // MARK: Codex
    // Codex hooks (hooks.json) already follow Claude's schema: SessionStart, UserPromptSubmit,
    // PreToolUse, PermissionRequest, PostToolUse, Stop (last_assistant_message), … Tool names are
    // Bash, apply_patch, mcp__server__tool, update_plan, …

    static func codex(_ json: [String: Any]) -> [String: Any] {
        var out = json
        out["agent"] = AgentKind.codex.rawValue
        let tool = json["tool_name"] as? String ?? ""
        let input = json["tool_input"] as? [String: Any] ?? [:]
        switch tool {
        case "apply_patch":
            if let patch = input.values.compactMap({ $0 as? String }).first(where: { $0.contains("*** ") }),
               let target = patchTarget(patch) {
                out["tool_name"] = target.added ? "Write" : "Edit"
                var i = input
                i["file_path"] = target.path
                out["tool_input"] = i
            } else {
                out["tool_name"] = "Edit"
            }
        case "update_plan":
            // {plan: [{step, status}]} -> TodoWrite todos.
            if let plan = input["plan"] as? [[String: Any]] {
                out["tool_name"] = "TodoWrite"
                out["tool_input"] = ["todos": plan.map { p -> [String: Any] in
                    let step = p["step"] as? String ?? ""
                    return ["content": step, "activeForm": step, "status": p["status"] as? String ?? "pending"]
                }]
            }
        default: break
        }
        return out
    }

    /// First file named in an apply_patch body ("*** Update File: x" / "*** Add File: x").
    static func patchTarget(_ patch: String) -> (path: String, added: Bool)? {
        for line in patch.components(separatedBy: .newlines) {
            for (prefix, added) in [("*** Update File: ", false), ("*** Add File: ", true), ("*** Delete File: ", false)]
            where line.hasPrefix(prefix) {
                let p = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
                if !p.isEmpty { return (p, added) }
            }
        }
        return nil
    }

    // MARK: Gemini
    // Gemini CLI hooks (~/.gemini/settings.json): common fields session_id, transcript_path, cwd,
    // hook_event_name, timestamp. BeforeAgent{prompt}, AfterAgent{prompt, prompt_response},
    // BeforeTool/AfterTool{tool_name, tool_input, tool_response}, Notification{notification_type,
    // message, details}, PreCompress{trigger}, SessionStart{source}, SessionEnd{reason}.

    static let geminiEvents: [String: String] = [
        "BeforeAgent": "UserPromptSubmit",
        "AfterAgent": "Stop",
        "BeforeTool": "PreToolUse",
        "AfterTool": "PostToolUse",
        "PreCompress": "PreCompact",
    ]

    static func gemini(_ json: [String: Any]) -> [String: Any] {
        var out = json
        out["agent"] = AgentKind.gemini.rawValue
        let event = json["hook_event_name"] as? String ?? ""
        out["hook_event_name"] = geminiEvents[event] ?? event
        switch event {
        case "AfterAgent":
            out["last_assistant_message"] = json["prompt_response"] as? String ?? ""
        case "Notification":
            if json["notification_type"] as? String == "ToolPermission" { out["notification_type"] = "permission_prompt" }
        case "BeforeTool", "AfterTool":
            let (name, input) = geminiTool(json["tool_name"] as? String ?? "", json["tool_input"] as? [String: Any] ?? [:])
            out["tool_name"] = name
            out["tool_input"] = input
        default: break
        }
        return out
    }

    /// Gemini built-in tool -> Claude tool name + the input keys ToolDescriber reads.
    static func geminiTool(_ name: String, _ input: [String: Any]) -> (String, [String: Any]) {
        var i = input
        func path(_ keys: String...) {
            if i["file_path"] == nil, let v = keys.lazy.compactMap({ input[$0] as? String }).first { i["file_path"] = v }
        }
        switch name {
        case "run_shell_command": return ("Bash", i)
        case "read_file": path("absolute_path", "path"); return ("Read", i)
        case "read_many_files": return ("Read", i)
        case "write_file": path("absolute_path", "path"); return ("Write", i)
        case "replace", "edit": path("absolute_path", "path"); return ("Edit", i)
        case "glob": return ("Glob", i)
        case "search_file_content", "grep_search", "grep": return ("Grep", i)
        case "list_directory", "ls": return ("LS", i)
        case "google_web_search", "web_search": return ("WebSearch", i)
        case "web_fetch":
            if i["url"] == nil, let prompt = input["prompt"] as? String,
               let r = prompt.range(of: #"https?://\S+"#, options: .regularExpression) {
                i["url"] = String(prompt[r])
            }
            return ("WebFetch", i)
        case "write_todos":
            let todos = (input["todos"] as? [[String: Any]] ?? []).map { t -> [String: Any] in
                let text = t["description"] as? String ?? t["content"] as? String ?? ""
                let status = t["status"] as? String ?? "pending"
                return ["content": text, "activeForm": text, "status": status == "cancelled" ? "completed" : status]
            }
            return ("TodoWrite", ["todos": todos])
        default: return (name, i)
        }
    }
}

/// Small "Codex" / "Gemini" capsule next to a session name; nothing for Claude.
struct AgentTag: View {
    let agent: String
    var body: some View {
        let kind = AgentKind(header: agent)
        if kind != .claude {
            Text(kind.title)
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(kind.tint)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Capsule().fill(kind.tint.opacity(0.18)))
                .fixedSize()
        }
    }
}
