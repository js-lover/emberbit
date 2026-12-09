import AppKit
import ApplicationServices

/// Measures how much free menu-bar space there is on each side of the notch (or of the screen
/// center on notch-less Macs), so the island's wings never cover menus or status icons.
///
/// - Status items (right side icons) are separate windows at layer 25: their bounds are readable
///   without any permission.
/// - The frontmost app's menus (which macOS also spills to the right of the notch) need the
///   Accessibility API. Without that permission `complete` is false and callers stay narrow.
enum MenuBarScanner {
    struct Free: Equatable {
        var left: CGFloat
        var right: CGFloat
        var complete: Bool
    }

    /// Plain values captured on the main thread so the scan can run on a background queue.
    struct Input {
        let screenFrame: CGRect
        let primaryHeight: CGFloat
        let gapLeft: CGFloat
        let gapRight: CGFloat
        let frontPid: pid_t?
        let allPids: [pid_t]
    }

    static var axTrusted: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    private static let queue = DispatchQueue(label: "emberbit.menuscan", qos: .utility)
    nonisolated(unsafe) private static var extrasPids: [pid_t] = []
    nonisolated(unsafe) private static var lastFullScan = Date.distantPast
    nonisolated(unsafe) private static var busy = false

    /// Measures free space on each side. Runs off the main thread; completion on main.
    static func scan(_ input: Input, completion: @escaping (Free) -> Void) {
        guard !busy else { return }
        busy = true
        queue.async {
            let free = measure(input)
            DispatchQueue.main.async {
                busy = false
                completion(free)
            }
        }
    }

    private static func measure(_ i: Input) -> Free {
        guard AXIsProcessTrusted() else {
            return Free(left: 0, right: 0, complete: false)
        }
        let topCG = i.primaryHeight - i.screenFrame.maxY // AX uses a top-left origin on the primary screen
        let sf = i.screenFrame
        var leftEdge = sf.minX
        var rightEdge = sf.maxX

        func consider(_ r: CGRect) {
            guard r.width > 1, r.height > 1, r.height < 60,
                  r.minY < topCG + 40, r.maxY > topCG - 1,
                  r.maxX > sf.minX + 1, r.minX < sf.maxX else { return }
            if r.maxX <= i.gapLeft + 2 { leftEdge = max(leftEdge, r.maxX) }
            else if r.minX >= i.gapRight - 2 { rightEdge = min(rightEdge, r.minX) }
        }

        // Status items: find the apps that own some every ~15 s (slow), re-read their frames every time (fast).
        if Date().timeIntervalSince(lastFullScan) > 15 {
            lastFullScan = Date()
            extrasPids = i.allPids.filter { !frames(pid: $0, attribute: kAXExtrasMenuBarAttribute).isEmpty }
        }
        for pid in extrasPids {
            for r in frames(pid: pid, attribute: kAXExtrasMenuBarAttribute) { consider(r) }
        }
        // The frontmost app's menus (macOS spills them to the right of the notch when they don't fit).
        if let pid = i.frontPid {
            for r in frames(pid: pid, attribute: kAXMenuBarAttribute) { consider(r) }
        }
        return Free(left: max(0, i.gapLeft - leftEdge), right: max(0, rightEdge - i.gapRight), complete: true)
    }

    private static func frames(pid: pid_t, attribute: String) -> [CGRect] {
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.15)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, attribute as CFString, &bar) == .success, let bar,
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        let barEl = bar as! AXUIElement // swiftlint:disable:this force_cast
        AXUIElementSetMessagingTimeout(barEl, 0.15)
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(barEl, kAXChildrenAttribute as CFString, &kids) == .success,
              let items = kids as? [AXUIElement] else { return [] }
        return items.compactMap { item in
            var posRef: CFTypeRef?, sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &posRef) == .success,
                  AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sizeRef) == .success,
                  let posRef, let sizeRef,
                  CFGetTypeID(posRef) == AXValueGetTypeID(), CFGetTypeID(sizeRef) == AXValueGetTypeID() else { return nil }
            var p = CGPoint.zero, sz = CGSize.zero
            AXValueGetValue(posRef as! AXValue, .cgPoint, &p) // swiftlint:disable:this force_cast
            AXValueGetValue(sizeRef as! AXValue, .cgSize, &sz) // swiftlint:disable:this force_cast
            return CGRect(origin: p, size: sz)
        }
    }
}

/// Measures verb widths so the spinner only picks words that fit the wing.
enum TextMetrics {
    static func width(_ s: String, size: CGFloat, weight: NSFont.Weight = .semibold) -> CGFloat {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        return ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }
}
