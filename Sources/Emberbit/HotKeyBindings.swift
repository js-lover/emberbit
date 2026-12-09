import AppKit
import Carbon
import SwiftUI

extension Notification.Name {
    /// Bindings changed: re-register global shortcuts.
    static let emberbitHotKeysChanged = Notification.Name("emberbitHotKeysChanged")
    /// A recorder is listening: release global shortcuts so the keys reach it.
    static let emberbitHotKeysPause = Notification.Name("emberbitHotKeysPause")
}

enum HotKeyAction: String, CaseIterable, Identifiable {
    case peek, allow, deny, terminal, next, prev

    var id: String { rawValue }

    var hotKeyId: UInt32 {
        switch self {
        case .peek: 1
        case .allow: 2
        case .deny: 3
        case .terminal: 4
        case .next: 5
        case .prev: 6
        }
    }

    var title: String {
        switch self {
        case .peek: L("Adayı aç / kapat", "Open / close island")
        case .allow: L("İzin ver", "Allow")
        case .deny: L("Reddet", "Deny")
        case .terminal: L("Terminale git", "Go to terminal")
        case .next: L("Sonraki oturum", "Next session")
        case .prev: L("Önceki oturum", "Previous session")
        }
    }

    var defaultBinding: HotKeyBinding {
        let m = HotKeyBinding.optCmd
        switch self {
        case .peek: return HotKeyBinding(keyCode: UInt32(kVK_ANSI_C), mods: m, label: "C")
        case .allow: return HotKeyBinding(keyCode: UInt32(kVK_Return), mods: m, label: "↩")
        case .deny: return HotKeyBinding(keyCode: UInt32(kVK_Delete), mods: m, label: "⌫")
        case .terminal: return HotKeyBinding(keyCode: UInt32(kVK_ANSI_T), mods: m, label: "T")
        case .next: return HotKeyBinding(keyCode: UInt32(kVK_ANSI_RightBracket), mods: m, label: "]")
        case .prev: return HotKeyBinding(keyCode: UInt32(kVK_ANSI_LeftBracket), mods: m, label: "[")
        }
    }

    var defaultsKey: String { "hotkey.\(rawValue)" }

    /// nil = disabled. Missing setting = default binding.
    func current(_ d: UserDefaults = .standard) -> HotKeyBinding? {
        guard let raw = d.string(forKey: defaultsKey) else { return defaultBinding }
        return HotKeyBinding(encoded: raw)
    }

    func set(_ b: HotKeyBinding?, _ d: UserDefaults = .standard) {
        if b == defaultBinding { d.removeObject(forKey: defaultsKey) } else { d.set(b?.encoded ?? "", forKey: defaultsKey) }
    }
}

/// A Carbon key code + Carbon modifier mask, plus the key's printable label.
struct HotKeyBinding: Equatable {
    var keyCode: UInt32
    var mods: UInt32
    var label: String

    static let optCmd = UInt32(cmdKey | optionKey)

    var encoded: String { "\(keyCode)|\(mods)|\(label)" }

    init(keyCode: UInt32, mods: UInt32, label: String) {
        self.keyCode = keyCode; self.mods = mods; self.label = label
    }

    init?(encoded raw: String) {
        let parts = raw.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let k = UInt32(parts[0]), let m = UInt32(parts[1]) else { return nil }
        self.init(keyCode: k, mods: m, label: String(parts[2]))
    }

    var display: String {
        var s = ""
        if mods & UInt32(controlKey) != 0 { s += "⌃" }
        if mods & UInt32(optionKey) != 0 { s += "⌥" }
        if mods & UInt32(shiftKey) != 0 { s += "⇧" }
        if mods & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + label
    }

    /// Needs ⌘, ⌥ or ⌃ — a bare key or ⇧+key would swallow normal typing system-wide.
    var isUsable: Bool { mods & UInt32(cmdKey | optionKey | controlKey) != 0 }

    static func carbonMods(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    static let specialLabels: [Int: String] = [
        kVK_Return: "↩", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_Tab: "⇥", kVK_Space: "Space",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    init?(event e: NSEvent) {
        let label = Self.specialLabels[Int(e.keyCode)] ?? e.charactersIgnoringModifiers?.uppercased() ?? ""
        guard !label.isEmpty, !label.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        self.init(keyCode: UInt32(e.keyCode), mods: Self.carbonMods(e.modifierFlags.intersection(.deviceIndependentFlagsMask)), label: label)
    }
}

/// Click, press the new combination; Esc cancels.
struct ShortcutRecorder: View {
    let action: HotKeyAction
    @State private var binding: HotKeyBinding?
    @State private var recording = false
    @State private var monitor: Any?
    @State private var hint: String?

    var body: some View {
        HStack(spacing: 6) {
            if let hint { Text(hint).font(.caption).foregroundStyle(.orange) }
            else if let b = binding, HotKeys.failed.contains(action.hotKeyId), b == action.current() {
                Text(L("başka uygulamada kullanımda", "in use by another app")).font(.caption).foregroundStyle(.orange)
            }
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? L("Kısayola bas…", "Press shortcut…") : (binding?.display ?? L("Kapalı", "Off")))
                    .monospaced()
                    .frame(minWidth: 92)
            }
            Button { save(nil) } label: { Image(systemName: "xmark.circle") }
                .buttonStyle(.borderless).help(L("Kapat", "Disable")).disabled(binding == nil)
            Button { save(action.defaultBinding) } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(.borderless).help(L("Varsayılan: \(action.defaultBinding.display)", "Default: \(action.defaultBinding.display)"))
                .disabled(binding == action.defaultBinding)
        }
        .onAppear { binding = action.current() }
        .onReceive(NotificationCenter.default.publisher(for: .emberbitHotKeysChanged)) { _ in binding = action.current() }
        .onDisappear { if recording { stop() } }
    }

    private func start() {
        hint = nil
        recording = true
        NotificationCenter.default.post(name: .emberbitHotKeysPause, object: nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if Int(e.keyCode) == kVK_Escape && e.modifierFlags.intersection([.command, .option, .control]).isEmpty {
                stop(); return nil
            }
            guard let b = HotKeyBinding(event: e), b.isUsable else {
                hint = L("⌘, ⌥ veya ⌃ ile birlikte bas", "Press together with ⌘, ⌥ or ⌃")
                NSSound.beep()
                return nil
            }
            // Taking another action's combination moves it here.
            for other in HotKeyAction.allCases where other != action && other.current() == b { other.set(nil) }
            save(b)
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        NotificationCenter.default.post(name: .emberbitHotKeysChanged, object: nil)
    }

    private func save(_ b: HotKeyBinding?) {
        hint = nil
        action.set(b)
        binding = action.current()
        if !recording { NotificationCenter.default.post(name: .emberbitHotKeysChanged, object: nil) }
    }
}
