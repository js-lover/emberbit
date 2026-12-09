import Foundation
import SwiftUI

/// "YOLO listesi": permission requests that match a trusted rule are allowed without a card or sound.
///
/// Rule syntax (close to Claude Code's permission rules), one per line:
///   `Read`                         any input
///   `mcp__github__*`               tool-name prefix
///   `Bash`                         any command (chaining included — the user asked for it)
///   `Bash(git status)`             exact command
///   `Bash(git diff*)`, `Bash(npm run test:*)`   prefix (`:*` needs a word boundary)
///   `Edit(/Users/me/proj/**)`, `Read(~/notes/*.md)`, `Write(src/**)`   path glob (relative = session cwd)
///   `WebFetch(domain:example.com)` host or subdomain
enum AutoApprove {
    static let enabledKey = "autoApproveOn"
    static let rulesKey = "autoApproveRules"

    struct Preset: Identifiable {
        let id: String
        let rules: [String]
    }

    static var presets: [Preset] { [
        Preset(id: L("Salt-okur araçlar", "Read-only tools"), rules: ["Read", "Grep", "Glob", "LS", "WebSearch"]),
        Preset(id: L("git okuma", "git read"), rules: ["Bash(git status*)", "Bash(git diff*)", "Bash(git log*)",
                                        "Bash(git show*)", "Bash(git branch*)"]),
        Preset(id: L("Listeleme", "Listing"), rules: ["Bash(ls*)", "Bash(pwd)", "Bash(which *)"]),
    ] }

    /// Tools that must always reach the user.
    static let neverAuto: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    /// Characters / sequences that chain or redirect shell commands.
    static let shellMeta = [";", "&", "|", "`", "$(", "${", ">", "<", "\n", "\r"]

    struct Rule: Equatable {
        let tool: String
        let spec: String?

        /// Parses `Tool` or `Tool(spec)`. Returns nil for blank lines, comments and malformed rules.
        init?(_ raw: String) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            if let open = line.firstIndex(of: "(") {
                guard line.hasSuffix(")") else { return nil }
                let name = line[..<open].trimmingCharacters(in: .whitespaces)
                let inner = line[line.index(after: open)..<line.index(before: line.endIndex)]
                    .trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return nil }
                tool = name
                spec = inner.isEmpty || inner == "*" ? nil : inner
            } else {
                guard !line.contains(")") else { return nil }
                tool = line
                spec = nil
            }
            guard tool.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "*" }) else { return nil }
        }
    }

    static func parse(_ text: String) -> [Rule] {
        text.split(whereSeparator: \.isNewline).compactMap { Rule(String($0)) }
    }

    // MARK: Matching

    /// The first rule (as written) that allows this call, or nil.
    static func firstMatch(rules: [Rule], tool: String, input: [String: Any], cwd: String? = nil) -> Rule? {
        guard !neverAuto.contains(tool) else { return nil }
        return rules.first { matches($0, tool: tool, input: input, cwd: cwd) }
    }

    static func matches(_ rule: Rule, tool: String, input: [String: Any], cwd: String? = nil) -> Bool {
        guard !neverAuto.contains(tool), toolMatches(rule.tool, tool) else { return false }
        guard let spec = rule.spec else { return true }
        switch tool {
        case "Bash":
            guard let cmd = input["command"] as? String else { return false }
            return bashMatches(spec: spec, command: cmd)
        case "WebFetch":
            guard spec.hasPrefix("domain:"), let url = input["url"] as? String else { return false }
            return domainMatches(String(spec.dropFirst("domain:".count)), url: url)
        default:
            guard let path = (input["file_path"] ?? input["notebook_path"] ?? input["path"]) as? String else { return false }
            return pathMatches(glob: spec, path: path, cwd: cwd)
        }
    }

    static func toolMatches(_ pattern: String, _ tool: String) -> Bool {
        if pattern.hasSuffix("*") {
            let prefix = pattern.dropLast()
            return !prefix.isEmpty && tool.hasPrefix(prefix)
        }
        return pattern == tool
    }

    /// True if the command could chain, substitute or redirect.
    static func hasShellMeta(_ command: String) -> Bool {
        shellMeta.contains { command.contains($0) }
    }

    static func bashMatches(spec: String, command raw: String) -> Bool {
        if hasShellMeta(raw) { return false }
        let cmd = raw.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty else { return false }
        if spec.hasSuffix(":*") {
            let prefix = String(spec.dropLast(2)).trimmingCharacters(in: .whitespaces)
            return !prefix.isEmpty && (cmd == prefix || cmd.hasPrefix(prefix + " "))
        }
        if spec.hasSuffix("*") {
            let prefix = String(spec.dropLast())
            let bare = prefix.trimmingCharacters(in: .whitespaces)
            guard !bare.isEmpty else { return false }
            return cmd.hasPrefix(prefix) || cmd == bare
        }
        return cmd == spec
    }

    static func domainMatches(_ domain: String, url: String) -> Bool {
        let d = domain.trimmingCharacters(in: .whitespaces).lowercased()
        guard !d.isEmpty, let host = URL(string: url)?.host?.lowercased() else { return false }
        return host == d || host.hasSuffix("." + d)
    }

    /// `**` crosses folders, `*` and `?` don't. Relative globs are anchored at `cwd`.
    static func pathMatches(glob raw: String, path: String, cwd: String?) -> Bool {
        let comps = path.split(separator: "/")
        guard path.hasPrefix("/"), !comps.contains(".."), !comps.contains(".") else { return false }
        var glob = raw
        if glob.hasPrefix("~/") {
            glob = NSHomeDirectory() + glob.dropFirst(1)
        } else if glob.hasPrefix("//") {
            glob = String(glob.dropFirst())
        } else if !glob.hasPrefix("/") {
            guard let cwd, cwd.hasPrefix("/") else { return false }
            if glob.hasPrefix("./") { glob = String(glob.dropFirst(2)) }
            glob = (cwd.hasSuffix("/") ? cwd : cwd + "/") + glob
        }
        return globRegex(glob).map { path.range(of: $0, options: .regularExpression) != nil } ?? false
    }

    static func globRegex(_ glob: String) -> String? {
        var re = "^"
        var chars = Array(glob)[...]
        while let c = chars.popFirst() {
            switch c {
            case "*":
                if chars.first == "*" {
                    chars.removeFirst()
                    if chars.first == "/" { chars.removeFirst(); re += "(?:.*/)?" } else { re += ".*" }
                } else {
                    re += "[^/]*"
                }
            case "?": re += "[^/]"
            default: re += NSRegularExpression.escapedPattern(for: String(c))
            }
        }
        return re + "$"
    }

    // MARK: Store glue

    /// The same body `SessionStore.resolve(_, .allow)` sends for a PermissionRequest.
    static var allowBody: Data {
        let out: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "allow"]]]
        return (try? JSONSerialization.data(withJSONObject: out, options: .sortedKeys)) ?? Data()
    }

    /// Reads the user's settings; nil when off or nothing matches.
    static func match(tool: String, input: [String: Any], cwd: String?, defaults: UserDefaults = .standard) -> Rule? {
        guard defaults.bool(forKey: enabledKey) else { return nil }
        return firstMatch(rules: parse(defaults.string(forKey: rulesKey) ?? ""), tool: tool, input: input, cwd: cwd)
    }

    /// Adds rules that aren't in the text yet.
    static func adding(_ new: [String], to text: String) -> String {
        var lines = text.split(whereSeparator: \.isNewline).map(String.init)
        let have = Set(lines.map { $0.trimmingCharacters(in: .whitespaces) })
        lines += new.filter { !have.contains($0) }
        return lines.joined(separator: "\n")
    }
}

struct AutoApproveSettingsSection: View {
    @AppStorage(AutoApprove.enabledKey) private var on = false
    @AppStorage(AutoApprove.rulesKey) private var rules = ""

    private var invalid: [String] {
        rules.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && AutoApprove.Rule($0) == nil }
    }

    var body: some View {
        Section(L("Otomatik onay", "Auto-approve")) {
            Toggle(L("Güvendiğim araçları kart göstermeden onayla", "Approve trusted tools without showing a card"), isOn: $on)
            if on {
                TextEditor(text: $rules)
                    .font(.system(.callout, design: .monospaced))
                    .frame(minHeight: 90)
                    .overlay(alignment: .topLeading) {
                        if rules.isEmpty {
                            Text(L("Her satıra bir kural: Read, Bash(git status*), Edit(src/**), WebFetch(domain:example.com)", "One rule per line: Read, Bash(git status*), Edit(src/**), WebFetch(domain:example.com)"))
                                .font(.callout).foregroundStyle(.tertiary).padding(.top, 1).padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
                HStack {
                    Text(L("Hazır:", "Presets:")).foregroundStyle(.secondary)
                    ForEach(AutoApprove.presets) { p in
                        Button(p.id) { rules = AutoApprove.adding(p.rules, to: rules) }
                    }
                }
                if !invalid.isEmpty {
                    Text(L("Anlaşılmayan kural: \(invalid.joined(separator: ", "))", "Unrecognized rule: \(invalid.joined(separator: ", "))")).font(.caption).foregroundStyle(.orange)
                }
                Text(L("Bash kuralları ; && || | ` $( > < veya yeni satır gibi zincirleme/yönlendirme içeren komutlarla eşleşmez (yalnızca çıplak \"Bash\" hepsini onaylar). Sorular (AskUserQuestion) asla otomatik onaylanmaz.", "Bash rules never match commands with chaining/redirection such as ; && || | ` $( > < or a newline (only a bare \"Bash\" approves them all). Questions (AskUserQuestion) are never auto-approved."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
