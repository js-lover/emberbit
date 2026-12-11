import AppKit
import Combine
import SwiftUI

enum IslandMode: Equatable { case hidden, compact, expanded }

struct NotchGeometry: Equatable {
    var hasNotch = false
    var notchWidth: CGFloat = 0
    var notchHeight: CGFloat = 32
    var screenFrame: CGRect = .zero

    static let compactWing: CGFloat = 112
    static let expandedWidth: CGFloat = 520
    static let barlessCompactWidth: CGFloat = 270
}

final class NotchPanel: NSPanel {
    init(rect: NSRect) {
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class NotchController: ObservableObject {
    @Published private(set) var mode: IslandMode = .hidden
    @Published private(set) var geo = NotchGeometry()
    @Published var islandSize: CGSize = .zero
    @Published private(set) var hovering = false
    @Published private(set) var typing = false
    @Published private(set) var composing = false
    /// Images waiting to be sent with the next reply / new chat.
    @Published private(set) var attachments: [URL] = []

    func addAttachments(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        withAnimation(.spring(response: 0.3)) { attachments.append(contentsOf: urls.prefix(max(0, 6 - attachments.count))) }
    }
    /// Dropped images go to the reply box when the shown session accepts replies, else to a new chat.
    func attachFromDrop(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let canReply = store.displayed.map { $0.canQuickReply && store.permissions(for: $0.id).isEmpty } ?? false
        if !composing && !canReply { setComposing(true) }
        addAttachments(urls)
    }

    func removeAttachment(_ url: URL) { withAnimation(.spring(response: 0.3)) { attachments.removeAll { $0 == url } } }
    func clearAttachments() { attachments = [] }
    /// Current wing widths (left of / right of the notch), adapted to free menu-bar space.
    @Published private(set) var leftWing: CGFloat = NotchGeometry.compactWing
    @Published private(set) var rightWing: CGFloat = NotchGeometry.compactWing
    @Published private(set) var menuScanComplete = false
    @AppStorage("avoidMenuOverlap") var avoidMenuOverlap = true

    func setComposing(_ on: Bool) {
        composing = on
        if !on { clearAttachments() }
        setTyping(on)
    }
    @AppStorage("screenMode") var screenMode = "notch"
    @AppStorage("hoverRevealIdle") var hoverRevealIdle = true
    private var lastScreenMode = ""

    /// Whether the user can currently see the island (same screen as the cursor, not locked).
    var islandInView: Bool {
        !Notifier.screenLocked && geo.screenFrame.contains(NSEvent.mouseLocation)
    }

    let store: SessionStore
    private var panel: NotchPanel!
    private var monitors: [Any] = []
    private var bag = Set<AnyCancellable>()
    private var autoExpandUntil: Date?
    private var hoverWork: DispatchWorkItem?
    private var leaveWork: DispatchWorkItem?
    private var peekRequested = false
    private var pendingHover = false

    static let windowSize = CGSize(width: 640, height: 600)

    init(store: SessionStore) {
        self.store = store
    }

    func start() {
        panel = NotchPanel(rect: NSRect(origin: .zero, size: Self.windowSize))
        let root = IslandRoot(ctl: self, store: store)
        let host = FirstMouseHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: Self.windowSize)
        panel.contentView = host
        layout()
        panel.orderFrontRegardless()

        // Wings follow the menu bar: rescan every second and right away when another app comes forward.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if self?.mode != .expanded { self?.updateWings() } }
        }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { MainActor.assumeIsolated { self?.updateWings() } }
            }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: .emberbitStartCompose)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in withAnimation(.spring(response: 0.3)) { self?.setComposing(true) } }
            .store(in: &bag)

        lastScreenMode = screenMode
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.screenMode != self.lastScreenMode else { return }
                self.lastScreenMode = self.screenMode
                self.layout()
            }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.layout() }
            .store(in: &bag)

        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.recompute() }
            .store(in: &bag)

        store.$attentionPulse.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.flash(seconds: 6) }
            .store(in: &bag)

        store.$celebration.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.flash(seconds: 3.5) }
            .store(in: &bag)

        let handler: (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { e in handler(e); return e }) {
            monitors.append(l)
        }
        // ⌘V with an image on the clipboard attaches it instead of pasting text.
        if let k = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  e.charactersIgnoringModifiers?.lowercased() == "v" else { return e }
            return MainActor.assumeIsolated {
                guard let self, self.typing, ImageAttachments.pasteboardHasImage() else { return e }
                self.addAttachments(ImageAttachments.save())
                return nil
            }
        }) {
            monitors.append(k)
        }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.recompute() }
        }
        // Mouse-moved events are not delivered reliably while the cursor is over a non-key panel,
        // so poll the cursor position too. NSEvent.mouseLocation is cheap.
        // Cheaper when nothing is on screen: 10 Hz while hidden, nothing while locked/asleep.
        var tick = 0
        let poll = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !SystemState.shared.away else { return }
                tick &+= 1
                if self.mode == .hidden && !self.typing {
                    guard self.hoverRevealIdle, tick % 2 == 0 else { return }
                }
                self.mouseMoved()
            }
        }
        RunLoop.main.add(poll, forMode: .common)
    }

    // MARK: Layout

    private func targetScreen() -> NSScreen? {
        switch screenMode {
        case "mouse":
            let p = NSEvent.mouseLocation
            return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
        case "main":
            return NSScreen.main ?? NSScreen.screens.first
        default:
            return NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
        }
    }

    func setTyping(_ on: Bool) {
        typing = on
        if on { panel.makeKey() } else { panel.makeFirstResponder(nil) }
        recompute()
    }

    func layout() {
        guard let screen = targetScreen() else { return }
        var g = NotchGeometry()
        g.screenFrame = screen.frame
        if screen.safeAreaInsets.top > 0,
           let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            g.hasNotch = true
            g.notchWidth = screen.frame.width - l.width - r.width
            g.notchHeight = screen.safeAreaInsets.top
        } else {
            g.hasNotch = false
            g.notchWidth = 0
            let bar = screen.frame.maxY - screen.visibleFrame.maxY
            // No notch: a floating pill slightly taller than the menu bar, Dynamic Island style.
            g.notchHeight = max(30, min(bar > 0 ? bar + 6 : 30, 36))
        }
        geo = g
        let f = screen.frame
        let origin = NSPoint(x: f.midX - Self.windowSize.width / 2, y: f.maxY - Self.windowSize.height)
        panel.setFrame(NSRect(origin: origin, size: Self.windowSize), display: true)
    }

    // MARK: State

    var compactSize: CGSize {
        geo.hasNotch
            ? CGSize(width: geo.notchWidth + leftWing + rightWing, height: geo.notchHeight)
            : CGSize(width: leftWing + rightWing, height: geo.notchHeight)
    }

    /// Horizontal shift that keeps the notch gap aligned when the wings differ in width.
    var compactOffset: CGFloat { (rightWing - leftWing) / 2 }

    static let minWing: CGFloat = 40

    /// EMBERBIT_DEBUG only: EMBERBIT_FAKE_GAP="left,right" pretends the notch is elsewhere (tests wing fitting).
    static let debugGap: (CGFloat, CGFloat)? = {
        let env = ProcessInfo.processInfo.environment
        guard env["EMBERBIT_DEBUG"] == "1", let v = env["EMBERBIT_FAKE_GAP"]?.split(separator: ","), v.count == 2,
              let l = Double(v[0]), let r = Double(v[1]) else { return nil }
        return (CGFloat(l), CGFloat(r))
    }()

    /// Re-measures free menu-bar space (in the background) and resizes the wings.
    func updateWings() {
        guard let screen = NSScreen.screens.first(where: { $0.frame == geo.screenFrame }) else { return }
        let full = geo.hasNotch ? NotchGeometry.compactWing : NotchGeometry.barlessCompactWidth / 2
        guard avoidMenuOverlap else { applyWings(full, full, complete: true); return }
        let mid = geo.screenFrame.midX
        let input = MenuBarScanner.Input(
            screenFrame: screen.frame,
            primaryHeight: NSScreen.screens.first?.frame.height ?? screen.frame.height,
            gapLeft: Self.debugGap?.0 ?? (geo.hasNotch ? mid - geo.notchWidth / 2 : mid),
            gapRight: Self.debugGap?.1 ?? (geo.hasNotch ? mid + geo.notchWidth / 2 : mid),
            frontPid: NSWorkspace.shared.frontmostApplication.map(\.processIdentifier).flatMap { $0 == getpid() ? nil : $0 },
            allPids: NSWorkspace.shared.runningApplications.map(\.processIdentifier)
        )
        MenuBarScanner.scan(input) { [weak self] free in
            MainActor.assumeIsolated {
                guard let self else { return }
                let margin: CGFloat = 8
                var l = full, r = full
                if free.complete {
                    l = min(full, max(Self.minWing, free.left - margin))
                    r = min(full, max(Self.minWing, free.right - margin))
                } else {
                    // No Accessibility permission: menus unknown, stay narrow (mascot + ✻).
                    l = Self.minWing
                    r = Self.minWing + 6
                }
                if !self.geo.hasNotch { let m = min(l, r); l = m; r = m } // the pill stays centered
                self.applyWings(l, r, complete: free.complete)
            }
        }
    }

    private func applyWings(_ l: CGFloat, _ r: CGFloat, complete: Bool) {
        menuScanComplete = complete
        guard abs(l - leftWing) > 0.5 || abs(r - rightWing) > 0.5 else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            leftWing = l
            rightWing = r
        }
    }

    func flash(seconds: Double) {
        autoExpandUntil = Date().addingTimeInterval(seconds)
        recompute()
    }

    /// Used by --snapshot rendering only.
    func debugSet(mode: IslandMode, geo: NotchGeometry) {
        self.mode = mode
        self.geo = geo
    }

    func debugSetComposing(_ on: Bool) { composing = on }

    func debugSetWings(_ l: CGFloat, _ r: CGFloat) { leftWing = l; rightWing = r }

    func togglePeek() {
        peekRequested.toggle()
        recompute()
    }

    func recompute() {
        let newMode: IslandMode
        if hovering || peekRequested || typing {
            newMode = .expanded
        } else if !store.permissions.isEmpty {
            newMode = .expanded
        } else if let until = autoExpandUntil, until > Date() {
            newMode = .expanded
        } else if store.isActive {
            newMode = .compact
        } else {
            newMode = .hidden
        }
        if newMode != mode {
            if newMode == .compact { store.releaseIdleSelectionIfAnotherActive() }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { mode = newMode }
        }
        updateMouseHandling()
    }

    /// The island's current rect in screen coordinates.
    private var islandRect: CGRect {
        let f = geo.screenFrame
        var size = islandSize
        if mode == .expanded {
            // Never trust a stale (still-compact) measurement while expanding.
            size.width = max(size.width, NotchGeometry.expandedWidth + 28)
            size.height = max(size.height, geo.notchHeight + 90)
        }
        if mode == .hidden || size == .zero {
            size = geo.hasNotch ? CGSize(width: geo.notchWidth, height: geo.notchHeight) : CGSize(width: 200, height: 4)
        }
        let dx = mode == .compact ? compactOffset : 0
        return CGRect(x: f.midX - size.width / 2 + dx, y: f.maxY - size.height, width: size.width, height: size.height)
    }

    private func mouseMoved() {
        let p = NSEvent.mouseLocation
        if screenMode != "notch", mode != .expanded, let s = targetScreen(), s.frame != geo.screenFrame {
            layout()
        }
        // Hysteresis: once open, the zone is generous so small overshoots don't close it.
        let pad: (CGFloat, CGFloat) = mode == .expanded ? (24, 28) : (8, 6)
        let inside = (mode != .hidden || hoverRevealIdle) && (islandRect.insetBy(dx: -pad.0, dy: -pad.1).contains(p)
            || (mode == .expanded && NSEvent.pressedMouseButtons != 0 && hovering))
        if inside != pendingHover {
            pendingHover = inside
            setHover(inside)
        }
        updateMouseHandling()
    }

    private func setHover(_ inside: Bool) {
        hoverWork?.cancel(); leaveWork?.cancel()
        if inside {
            let w = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.hovering = true
                    self?.recompute()
                }
            }
            hoverWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + (mode == .hidden ? 0.35 : 0.12), execute: w)
        } else {
            let w = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.hovering = false
                    self.peekRequested = false
                    self.recompute()
                }
            }
            leaveWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: w)
        }
    }

    private func updateMouseHandling() {
        let inside = islandRect.contains(NSEvent.mouseLocation)
        let shouldIgnore = !(inside && mode != .hidden)
        if panel.ignoresMouseEvents != shouldIgnore { panel.ignoresMouseEvents = shouldIgnore }
    }
}
