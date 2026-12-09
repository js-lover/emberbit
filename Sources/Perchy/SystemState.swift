import AppKit
import SwiftUI

/// Lock / display-sleep state, so the island can stay quiet and stop animating while nobody can see it.
@MainActor
final class SystemState: ObservableObject {
    static let shared = SystemState()

    @Published private(set) var locked = Notifier.screenLocked
    @Published private(set) var displayAsleep = false

    /// Nobody is looking at the screen.
    var away: Bool { locked || displayAsleep }

    private var observers: [NSObjectProtocol] = []

    private init() {
        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.locked = true }
        })
        observers.append(dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.locked = false }
        })
        let wnc = NSWorkspace.shared.notificationCenter
        observers.append(wnc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.displayAsleep = true }
        })
        observers.append(wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.displayAsleep = false
                self?.locked = Notifier.screenLocked
            }
        })
    }
}

/// Sound / notification policy: quiet hours and "mute while away".
enum Quiet {
    /// True when `minute` (minutes since midnight) falls in [start, end), wrapping past midnight.
    /// start == end means "off".
    static func inQuietHours(minute: Int, start: Int, end: Int) -> Bool {
        guard start != end else { return false }
        return start < end ? (minute >= start && minute < end) : (minute >= start || minute < end)
    }

    static func minuteOfDay(_ date: Date = Date()) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// Quiet hours: no sounds and no system notifications (the island still shows everything).
    static var quietHoursNow: Bool {
        let d = UserDefaults.standard
        guard d.bool(forKey: "quietHoursOn") else { return false }
        let start = d.object(forKey: "quietStart") as? Int ?? 23 * 60
        let end = d.object(forKey: "quietEnd") as? Int ?? 8 * 60
        return inQuietHours(minute: minuteOfDay(), start: start, end: end)
    }

    /// Sounds are skipped in quiet hours and (by default) while the screen is locked or asleep.
    @MainActor static var soundsMuted: Bool {
        let muteAway = UserDefaults.standard.object(forKey: "muteWhenAway") as? Bool ?? true
        return quietHoursNow || (muteAway && SystemState.shared.away)
    }
}

private struct AnimationsPausedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True while the screen is locked/asleep: TimelineViews stop redrawing.
    var animationsPaused: Bool {
        get { self[AnimationsPausedKey.self] }
        set { self[AnimationsPausedKey.self] = newValue }
    }
}
