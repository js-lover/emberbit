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

/// Sound / notification policy: quiet hours, manual mute / snooze, and "mute while away".
enum Quiet {
    static let manualMuteKey = "manualMute"
    static let muteUntilKey = "muteUntil"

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

    /// True while the user manually muted or snoozed alerts.
    static func isManuallyMuted(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        if defaults.bool(forKey: manualMuteKey) { return true }
        let until = defaults.double(forKey: muteUntilKey)
        return until > 0 && now.timeIntervalSince1970 < until
    }

    /// Human-readable status for the mute button tooltip (nil when unmuted).
    static func muteStatusText(now: Date = Date(), defaults: UserDefaults = .standard) -> String? {
        if defaults.bool(forKey: manualMuteKey) {
            return L("Sessizde — tekrar açmak için tıkla", "Muted — click to unmute")
        }
        let until = defaults.double(forKey: muteUntilKey)
        guard until > 0, now.timeIntervalSince1970 < until else { return nil }
        let mins = max(1, Int(ceil((until - now.timeIntervalSince1970) / 60)))
        return L("\(mins) dk boyunca sessiz — açmak için tıkla", "Muted for \(mins)m — click to unmute")
    }

    /// Quiet hours: no sounds and no system notifications (the island still shows everything).
    static var quietHoursNow: Bool {
        let d = UserDefaults.standard
        guard d.bool(forKey: "quietHoursOn") else { return false }
        let start = d.object(forKey: "quietStart") as? Int ?? 23 * 60
        let end = d.object(forKey: "quietEnd") as? Int ?? 8 * 60
        return inQuietHours(minute: minuteOfDay(), start: start, end: end)
    }

    /// System notifications are skipped during quiet hours and manual mute / snooze.
    static var notificationsMuted: Bool {
        quietHoursNow || isManuallyMuted()
    }

    /// Sounds are skipped in quiet hours, manual mute / snooze, and (by default) while the screen is locked or asleep.
    @MainActor static var soundsMuted: Bool {
        let muteAway = UserDefaults.standard.object(forKey: "muteWhenAway") as? Bool ?? true
        return notificationsMuted || (muteAway && SystemState.shared.away)
    }
}

/// Observable wrapper around manual mute / snooze so SwiftUI views stay in sync.
@MainActor
final class QuietState: ObservableObject {
    static let shared = QuietState()

    @Published private(set) var isMuted = false
    @Published private(set) var statusText: String?

    private let defaults: UserDefaults
    private var expiryTimer: Timer?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        refresh()
    }

    func refresh(now: Date = Date()) {
        expiryTimer?.invalidate()
        expiryTimer = nil
        let until = defaults.double(forKey: Quiet.muteUntilKey)
        if until > 0 && now.timeIntervalSince1970 >= until {
            defaults.removeObject(forKey: Quiet.muteUntilKey)
        }
        isMuted = Quiet.isManuallyMuted(now: now, defaults: defaults)
        statusText = Quiet.muteStatusText(now: now, defaults: defaults)
        if !defaults.bool(forKey: Quiet.manualMuteKey), until > now.timeIntervalSince1970 {
            let delay = max(1, until - now.timeIntervalSince1970 + 0.5)
            expiryTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    func toggleMute() {
        if Quiet.isManuallyMuted(defaults: defaults) {
            clearMute()
        } else {
            defaults.set(true, forKey: Quiet.manualMuteKey)
            defaults.removeObject(forKey: Quiet.muteUntilKey)
            refresh()
        }
    }

    func mute(forMinutes minutes: Int, now: Date = Date()) {
        defaults.set(false, forKey: Quiet.manualMuteKey)
        defaults.set(now.addingTimeInterval(Double(minutes * 60)).timeIntervalSince1970, forKey: Quiet.muteUntilKey)
        refresh(now: now)
    }

    func clearMute() {
        defaults.set(false, forKey: Quiet.manualMuteKey)
        defaults.removeObject(forKey: Quiet.muteUntilKey)
        refresh()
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
