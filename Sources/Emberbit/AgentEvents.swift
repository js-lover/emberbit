import Foundation
import SwiftUI

/// Coding agents that can report to the notch. Hooks identify themselves with the
/// `X-Emberbit-Agent` header; Claude Code's hooks send none.
enum AgentKind: String, CaseIterable, Identifiable {
    case claude, codex, gemini, antigravity
    var id: String { rawValue }

    init(header: String?) {
        self = AgentKind(rawValue: (header ?? "").trimmingCharacters(in: .whitespaces).lowercased()) ?? .claude
    }

    var title: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .antigravity: "Antigravity"
        }
    }

    var shortTitle: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .antigravity: "Antigravity"
        }
    }

    /// CLI executable name for launching a new chat from the notch; nil for desktop-only agents.
    var cliCommand: String? {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .gemini: "gemini"
        case .antigravity: nil
        }
    }

    /// Whether Emberbit currently reads plan usage limits for this agent.
    var hasPlanLimits: Bool { self == .claude }

    /// CLI agents that can be launched from the new-chat composer.
    static var cliLaunchable: [AgentKind] { [.claude, .codex, .gemini] }

    var tint: Color {
        switch self {
        case .claude: Palette.orange
        case .codex: Color(red: 0.45, green: 0.75, blue: 0.65)
        case .gemini: Color(red: 0.45, green: 0.6, blue: 1.0)
        case .antigravity: Color(red: 0.68, green: 0.55, blue: 1.0)
        }
    }
}

/// Maps Codex / Gemini / Antigravity hook payloads to the Claude Code hook shape that
/// `SessionStore.handle` understands (hook_event_name, session_id, cwd, tool_name, tool_input, …)
/// and tags them with `agent`.
enum AgentEvents {
    static func normalize(_ json: [String: Any], agent header: String?) -> [String: Any] {
        switch AgentKind(header: header) {
        case .claude: return json
        case .codex: return codex(json)
        case .gemini: return gemini(json)
        case .antigravity: return antigravity(json)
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
            let ntype = (json["notification_type"] as? String ?? "").lowercased()
            if ntype.contains("permission") {
                out["notification_type"] = "permission_prompt"
                if let details = json["details"] as? [String: Any],
                   let rawTool = details["tool_name"] as? String, !rawTool.isEmpty {
                    let (mapped, _) = geminiTool(rawTool, details)
                    out["tool_name"] = mapped
                    if (out["message"] as? String ?? "").isEmpty { out["message"] = mapped }
                }
            }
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

    // MARK: Antigravity
    // Antigravity hooks (~/.gemini/config/hooks.json) use camelCase protojson payloads:
    // common fields: conversationId, workspacePaths, cwd, hookEventName, lastUserInput, modelName.
    // PreToolUse / PostToolUse wrap tool info in toolCall: {id, name, args}.
    // PreInvocation carries invocationNum (0 = start of a new user turn).
    // Stop carries terminationReason ("NO_TOOL_CALL", "USER_CANCELED", ...).

    static func antigravity(_ json: [String: Any]) -> [String: Any] {
        var out: [String: Any] = ["agent": AgentKind.antigravity.rawValue]
        if let cid = json["conversationId"] as? String ?? json["session_id"] as? String {
            out["session_id"] = cid
        }
        let cwd = (json["cwd"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (json["workspacePaths"] as? [String])?.first
            ?? ""
        out["cwd"] = cwd
        let event = json["hookEventName"] as? String ?? json["hook_event_name"] as? String ?? ""
        switch event {
        case "SessionStart":
            out["hook_event_name"] = "SessionStart"
        case "PreInvocation":
            let num = (json["invocationNum"] as? NSNumber)?.intValue ?? 0
            if num == 0 {
                out["hook_event_name"] = "UserPromptSubmit"
                out["prompt"] = json["lastUserInput"] as? String ?? ""
            } else {
                out["hook_event_name"] = "PreInvocation"
            }
        case "PreToolUse", "PostToolUse":
            out["hook_event_name"] = event
            let call = json["toolCall"] as? [String: Any]
            let rawName = call?["name"] as? String ?? json["tool_name"] as? String ?? ""
            let rawArgs = call?["args"] as? [String: Any] ?? json["tool_input"] as? [String: Any] ?? [:]
            let (name, input) = antigravityTool(rawName, rawArgs)
            out["tool_name"] = name
            out["tool_input"] = input
            if event == "PreToolUse" {
                var workspaces = (json["workspacePaths"] as? [String] ?? []).filter { !$0.isEmpty }
                if !cwd.isEmpty, !workspaces.contains(cwd) { workspaces.append(cwd) }
                if antigravityNeedsPermission(rawName: rawName, args: rawArgs, filePath: input["file_path"] as? String, workspaces: workspaces) {
                    out["needs_permission"] = true
                }
            }
        case "Stop":
            if json["terminationReason"] as? String == "USER_CANCELED" {
                out["hook_event_name"] = "Notification"
                out["notification_type"] = "idle_prompt"
            } else {
                out["hook_event_name"] = "Stop"
            }
        default:
            out["hook_event_name"] = event
        }
        return out
    }

    /// Antigravity built-in tool -> Claude tool name + keys ToolDescriber / SessionStore read.
    static func antigravityTool(_ name: String, _ args: [String: Any]) -> (String, [String: Any]) {
        var i = args
        func first(_ keys: String...) -> String? {
            keys.lazy.compactMap { args[$0] as? String }.first { !$0.isEmpty }
        }
        func setPath(_ keys: String...) {
            if i["file_path"] == nil, let v = keys.lazy.compactMap({ args[$0] as? String }).first(where: { !$0.isEmpty }) {
                i["file_path"] = v
            }
        }
        switch name {
        case "run_command":
            if i["command"] == nil, let c = first("CommandLine", "command") { i["command"] = c }
            if i["description"] == nil, let d = first("toolSummary") { i["description"] = d }
            return ("Bash", i)
        case "read_file", "view_file", "view_file_outline", "view_code_item":
            setPath("Path", "AbsolutePath", "File", "path")
            return ("Read", i)
        case "write_file", "write_to_file":
            setPath("Path", "TargetFile", "path")
            return ("Write", i)
        case "edit_file", "replace_file_content", "multi_replace_file_content":
            setPath("Path", "TargetFile", "path")
            return ("Edit", i)
        case "find_by_name":
            if i["pattern"] == nil, let p = first("Pattern", "SearchDirectory") { i["pattern"] = p }
            return ("Glob", i)
        case "list_dir":
            return ("LS", i)
        case "grep_search":
            if i["pattern"] == nil, let q = first("Query", "pattern") { i["pattern"] = q }
            return ("Grep", i)
        case "search_web":
            if i["query"] == nil, let q = first("query", "Query") { i["query"] = q }
            return ("WebSearch", i)
        case "read_url_content":
            if i["url"] == nil, let u = first("Url", "url") { i["url"] = u }
            return ("WebFetch", i)
        case "invoke_subagent":
            if i["description"] == nil, let r = first("Role", "TypeName") { i["description"] = r }
            return ("Agent", i)
        case "ask_question":
            return ("AskUserQuestion", i)
        case "update_steps":
            let steps = (args["steps"] as? [[String: Any]] ?? []).map { s -> [String: Any] in
                let title = s["title"] as? String ?? ""
                let raw = s["status"] as? String ?? "pending"
                let status = (raw == "done" || raw == "skipped") ? "completed" : (raw == "in_progress" ? "in_progress" : "pending")
                return ["content": title, "activeForm": title, "status": status]
            }
            return ("TodoWrite", ["todos": steps])
        case "call_mcp_tool":
            let srv = first("ServerName") ?? "mcp"
            let tool = first("ToolName") ?? ""
            return ("mcp__\(srv)__\(tool)", i)
        default:
            return (name, i)
        }
    }

    /// Antigravity has no PermissionRequest hook, so PreToolUse flags calls that will pause for user approval:
    /// unsandboxed commands (`BypassSandbox: true` / `SafeToAutoRun: false`) and writes outside the workspace.
    static func antigravityNeedsPermission(rawName: String, args: [String: Any], filePath: String?, workspaces: [String]) -> Bool {
        if rawName == "run_command" {
            if (args["BypassSandbox"] as? Bool) == true { return true }
            if let safe = args["SafeToAutoRun"] as? Bool, !safe { return true }
            return false
        }
        let writeTools: Set<String> = ["write_file", "write_to_file", "edit_file", "replace_file_content", "multi_replace_file_content"]
        if writeTools.contains(rawName), let path = filePath, path.hasPrefix("/"), !workspaces.isEmpty {
            let norm = URL(fileURLWithPath: path).standardizedFileURL.path
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let exempt = ["/tmp", "/private/tmp", home + "/.gemini"]
            if exempt.contains(where: { norm == $0 || norm.hasPrefix($0 + "/") }) { return false }
            let inside = workspaces.contains { ws in
                let w = URL(fileURLWithPath: ws).standardizedFileURL.path
                return norm == w || norm.hasPrefix(w + "/")
            }
            return !inside
        }
        return false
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
