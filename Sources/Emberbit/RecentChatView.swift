import AppKit
import SwiftUI

/// Small copy button that copies text to the clipboard and flashes a checkmark.
struct CopyTextButton: View {
    let text: String
    @State private var copied = false
    @State private var hover = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            withAnimation(.easeOut(duration: 0.15)) { copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation(.easeOut(duration: 0.2)) { copied = false }
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(copied ? Palette.green : (hover ? Palette.text : Palette.text2))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(copied ? 0.16 : (hover ? 0.14 : 0.08))))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(copied ? L("Kopyalandı", "Copied") : L("Yanıtı kopyala", "Copy reply"))
    }
}

/// L("Son yanıt", "Last reply"): last assistant reply (markdown) with a disclosure for the short chat history.
struct RecentChatCard: View {
    let turns: [ChatTurn]
    /// Collapsed two-line preview; off when the summary card already shows the same reply.
    var showPreview = true
    @State private var expanded = false
    @State private var showHistory = false

    static func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }

    private var lastReply: ChatTurn? { turns.last { $0.role == .assistant } }
    private var history: [ChatTurn] {
        guard let last = lastReply, let i = turns.lastIndex(of: last) else { return turns }
        return Array(turns[..<i])
    }

    var body: some View {
        if let reply = lastReply {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.spring(response: 0.3)) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Palette.orangeLight)
                            Text(L("Son yanıt", "Last reply"))
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(Palette.text2)
                            Spacer()
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Palette.text3)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(expanded ? L("Daralt", "Collapse") : L("Tamamını ve kısa geçmişi göster", "Show all and recent history"))
                    CopyTextButton(text: reply.text)
                }

                if expanded {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            if showHistory {
                                ForEach(history) { t in ChatTurnRow(turn: t) }
                                Divider().overlay(Palette.text3.opacity(0.4))
                            }
                            Text(Self.markdown(reply.text))
                                .font(.system(size: 11.5))
                                .foregroundStyle(Palette.text.opacity(0.88))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxHeight: 170)
                    if !history.isEmpty {
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { showHistory.toggle() }
                        } label: {
                            Label(showHistory ? L("Geçmişi gizle", "Hide history") : L("Kısa geçmiş (\(history.count))", "Recent history (\(history.count))"),
                                  systemImage: showHistory ? "chevron.up.circle" : "clock.arrow.circlepath")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(Palette.orangeLight)
                        }
                        .buttonStyle(.plain)
                    }
                } else if showPreview {
                    Text(Self.markdown(reply.text))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.text.opacity(0.8))
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.spring(response: 0.3)) { expanded = true } }
                }
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
        }
    }
}

struct ChatTurnRow: View {
    let turn: ChatTurn
    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: turn.role == .user ? "person.fill" : "sparkle")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(turn.role == .user ? Palette.text3 : Palette.orangeLight)
                .frame(width: 12)
                .padding(.top, 2)
            Text(RecentChatCard.markdown(turn.text))
                .font(.system(size: 11))
                .foregroundStyle(turn.role == .user ? Palette.text2 : Palette.text.opacity(0.78))
                .lineLimit(turn.role == .user ? 3 : 6)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Mini Emberbits for running subagents (max 3 + "+N"), tooltip lists their descriptions.
struct SubagentMascots: View {
    let agents: [ActiveSubagent]
    var maxShown = 3

    var body: some View {
        if !agents.isEmpty {
            HStack(spacing: 2) {
                ForEach(agents.prefix(maxShown)) { _ in
                    MascotView(mood: .working, pixel: 1, fps: 8)
                }
                if agents.count > maxShown {
                    Text("+\(agents.count - maxShown)")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(Palette.text2)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .help(agents.map { "• " + $0.label }.joined(separator: "\n"))
        }
    }
}
