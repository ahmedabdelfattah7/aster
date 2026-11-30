import Foundation

/// One firing of an alert, e.g. "meds-morning on 30 Nov at 10:00".
public struct AlertInstance: Equatable, Sendable {
    public let alert: AlertSpec
    public let start: Date
    /// When it stops being active (repeats used up, or the group's next alert is due).
    public let end: Date
    /// The first showing plus each re-appearance, all before `end`.
    public let shows: [Date]

    public var key: String { "\(alert.id)@\(Int(start.timeIntervalSince1970))" }

    /// Index of the latest showing at or before `now` (0 = first showing).
    public func showIndex(at now: Date) -> Int? {
        shows.lastIndex { $0 <= now }
    }
}

/// What the user has dealt with. Persisted between launches.
public struct AlertState: Codable, Equatable, Sendable {
    /// Instance key → when Done was pressed.
    public var dismissed: [String: Date] = [:]
    /// Alert id → day ("yyyy-MM-dd") it was finished for (`doneEndsDay`).
    public var daysDone: [String: String] = [:]

    public init() {}

    mutating func prune(before cutoff: Date) {
        dismissed = dismissed.filter { $0.value >= cutoff }
    }
}

/// Pure scheduling rules — no timers, no state. Answers "what is active at
/// time X?" in the configured timezone.
///
/// Rules:
/// • an alert re-appears every `repeatEveryMinutes`, at most `maxRepeats` times
/// • it never carries into the next alert of its group (by default the group
///   is the alert itself, so the 10:00 dose can't overlap the 22:00 one, and a
///   15-minute water alert simply replaces the previous one)
/// • Done dismisses one firing; with `doneEndsDay` it ends the alert for the day
public struct AlertSchedule: Sendable {
    public let config: AlertsConfig
    public let calendar: Calendar

    public init(config: AlertsConfig) {
        self.config = config
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = config.timezone
        calendar = cal
    }

    public func repeatInterval(_ alert: AlertSpec) -> TimeInterval {
        Double(alert.repeatEveryMinutes ?? config.repeatEveryMinutes) * 60
    }

    public func maxRepeats(_ alert: AlertSpec) -> Int {
        alert.maxRepeats ?? config.maxRepeats
    }

    /// The longest an instance can stay active.
    public func window(_ alert: AlertSpec) -> TimeInterval {
        repeatInterval(alert) * Double(maxRepeats(alert) + 1)
    }

    public func dayKey(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Every scheduled firing of `alert` within `range`, in order.
    public func occurrences(of alert: AlertSpec, in range: ClosedRange<Date>) -> [Date] {
        var result: [Date] = []
        var day = calendar.startOfDay(for: range.lowerBound)
        while day <= range.upperBound {
            if alert.weekdays.contains(calendar.component(.weekday, from: day)) {
                for minute in alert.minutesOfDay {
                    if let date = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day),
                       range.contains(date) {
                        result.append(date)
                    }
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result.sorted()
    }

    /// Builds the firing of `alert` that starts at `start`.
    public func instance(of alert: AlertSpec, at start: Date) -> AlertInstance {
        let step = repeatInterval(alert)
        var end = start.addingTimeInterval(window(alert))
        for mate in config.alerts where mate.enabled && mate.group == alert.group {
            if let next = occurrences(of: mate, in: start.addingTimeInterval(1)...end).first {
                end = min(end, next)
            }
        }
        let shows = (0...max(0, maxRepeats(alert)))
            .map { start.addingTimeInterval(Double($0) * step) }
            .filter { $0 < end }
        return AlertInstance(alert: alert, start: start, end: end, shows: shows)
    }

    /// Everything active at `now`, most important first.
    public func activeInstances(at now: Date, state: AlertState) -> [AlertInstance] {
        var result: [AlertInstance] = []
        for alert in config.alerts where alert.enabled {
            for start in occurrences(of: alert, in: now.addingTimeInterval(-window(alert))...now) {
                if alert.doneEndsDay && state.daysDone[alert.id] == dayKey(start) { continue }
                let inst = instance(of: alert, at: start)
                guard now < inst.end, state.dismissed[inst.key] == nil else { continue }
                result.append(inst)
            }
        }
        return result.sorted { ($0.alert.priority, $0.start) > ($1.alert.priority, $1.start) }
    }
}

/// Tracks which alerts are active and which showings already happened.
/// Call `tick(now:)` regularly (every second is fine — it's cheap).
public final class AlertTracker {
    public private(set) var schedule: AlertSchedule
    public private(set) var state: AlertState
    public private(set) var active: [AlertInstance] = []
    /// Called whenever `state` changes, so it can be saved.
    public var onStateChange: ((AlertState) -> Void)?
    private var shownIndex: [String: Int] = [:]

    public init(config: AlertsConfig, state: AlertState = AlertState()) {
        schedule = AlertSchedule(config: config)
        self.state = state
    }

    /// The alert to show on the Touch Bar.
    public var top: AlertInstance? { active.first }

    public func update(config: AlertsConfig) {
        schedule = AlertSchedule(config: config)
    }

    /// Returns the showings that are due now: (instance, repeat index).
    /// Each showing is returned once. After a gap (sleep, launch) only the
    /// latest due showing is returned.
    public func tick(now: Date) -> [(AlertInstance, Int)] {
        active = schedule.activeInstances(at: now, state: state)
        var due: [(AlertInstance, Int)] = []
        for inst in active {
            guard let index = inst.showIndex(at: now), index > (shownIndex[inst.key] ?? -1) else { continue }
            shownIndex[inst.key] = index
            due.append((inst, index))
        }
        let live = Set(active.map(\.key))
        shownIndex = shownIndex.filter { live.contains($0.key) }
        return due
    }

    /// Done. `key` nil = the top alert.
    @discardableResult
    public func dismiss(key: String? = nil, now: Date) -> AlertInstance? {
        guard let key = key ?? top?.key else { return nil }
        state.dismissed[key] = now
        let id = String(key.split(separator: "@").first ?? "")
        let inst = active.first { $0.key == key }
        if let alert = inst?.alert ?? schedule.config.alerts.first(where: { $0.id == id }), alert.doneEndsDay {
            let start = inst?.start ?? Date(timeIntervalSince1970: Double(key.split(separator: "@").last.flatMap { Int($0) } ?? 0))
            state.daysDone[alert.id] = schedule.dayKey(start)
        }
        state.prune(before: now.addingTimeInterval(-3 * 86400))
        active.removeAll { $0.key == key }
        onStateChange?(state)
        return inst
    }
}
