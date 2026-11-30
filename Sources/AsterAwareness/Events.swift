import Foundation

public enum TestOutcome: String, Codable, Sendable {
    case passed, failed, unknown
}

public enum DayMoment: String, Codable, Sendable {
    case morning, lunch, lateNight, fridayAfternoon
}

/// Something Aster noticed. Produced by the awareness layer, consumed by the
/// behavior engine. Contains no screen contents — only coarse signals.
public enum AwarenessEvent: Equatable, Sendable {
    case appActivated(AppInfo)
    /// An app was just opened (launched), not merely switched to.
    case appLaunched(AppInfo)
    /// Spotify / Apple Music started, paused, stopped or changed track.
    case music(NowPlaying)
    case rapidSwitching(count: Int)
    case userIdle(seconds: Double)
    case userReturned(afterSeconds: Double)
    case codingMilestone(minutes: Int)
    case codingStopped(minutes: Int)
    case testsStarted(tool: String)
    case testsFinished(tool: String, outcome: TestOutcome)
    case buildFinished(success: Bool)
    case committed
    case taskCompleted(String)
    case browsing(SiteKind, host: String)
    case moment(DayMoment)
    case systemWillSleep
    case systemDidWake
}

// MARK: - Pure trackers (no AppKit, unit-tested)

/// Turns raw idle-seconds samples into idle / returned events.
public struct IdleTracker: Sendable {
    public var thresholds: [Double]
    private var fired: Set<Double> = []
    private var idleStart: Double?

    public init(thresholds: [Double]) {
        self.thresholds = thresholds.sorted()
    }

    /// `idle` = seconds since the last keyboard/mouse input.
    public mutating func sample(idle: Double) -> [AwarenessEvent] {
        var events: [AwarenessEvent] = []
        if idle < 3 {
            if let start = idleStart, !fired.isEmpty {
                events.append(.userReturned(afterSeconds: start))
            }
            idleStart = nil
            fired.removeAll()
            return events
        }
        idleStart = max(idleStart ?? 0, idle)
        for t in thresholds where idle >= t && !fired.contains(t) {
            fired.insert(t)
            events.append(.userIdle(seconds: t))
        }
        return events
    }
}

/// Measures continuous coding time. A session pauses while you're idle or in
/// a non-coding app, and ends after a longer break.
public struct SessionTracker: Sendable {
    public private(set) var activeSeconds: Double = 0
    public private(set) var inSession = false
    private var lastSample: Date?
    private var awaySince: Date?
    private var nextMilestone = 60
    public var endAfter: TimeInterval = 15 * 60
    public var activeIdleLimit: Double = 120

    public init() {}

    public var minutes: Int { Int(activeSeconds / 60) }

    public mutating func sample(now: Date, kind: AppKind?, idle: Double) -> [AwarenessEvent] {
        defer { lastSample = now }
        let dt = lastSample.map { min(30, max(0, now.timeIntervalSince($0))) } ?? 0
        let coding = (kind?.isCoding ?? false) && idle < activeIdleLimit
        var events: [AwarenessEvent] = []

        if coding {
            awaySince = nil
            inSession = true
            activeSeconds += dt
            if minutes >= nextMilestone {
                events.append(.codingMilestone(minutes: nextMilestone))
                nextMilestone += 60
            }
        } else if inSession {
            let away = awaySince ?? now
            awaySince = away
            if now.timeIntervalSince(away) >= endAfter {
                if minutes >= 20 { events.append(.codingStopped(minutes: minutes)) }
                reset()
            }
        }
        return events
    }

    public mutating func reset() {
        activeSeconds = 0
        inSession = false
        awaySince = nil
        nextMilestone = 60
    }
}

/// Fires "rapid switching" when you bounce between apps a lot.
public struct SwitchTracker: Sendable {
    private var stamps: [Date] = []
    private var cooldownUntil: Date = .distantPast
    public var window: TimeInterval = 25
    public var threshold = 7

    public init() {}

    public mutating func record(_ now: Date) -> AwarenessEvent? {
        stamps.append(now)
        stamps.removeAll { now.timeIntervalSince($0) > window }
        guard stamps.count >= threshold, now >= cooldownUntil else { return nil }
        cooldownUntil = now.addingTimeInterval(180)
        let count = stamps.count
        stamps.removeAll()
        return .rapidSwitching(count: count)
    }
}

/// Once-a-day moments: morning greeting, lunch, late night, Friday afternoon.
public struct MomentTracker: Sendable {
    private var firedOn: [DayMoment: String] = [:]
    public var lateNightStart = 21 * 60 + 30

    public init() {}

    public mutating func sample(now: Date, calendar: Calendar, active: Bool, coding: Bool) -> [AwarenessEvent] {
        guard active else { return [] }
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: now)
        let day = "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
        let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        var events: [AwarenessEvent] = []

        func fire(_ moment: DayMoment, when condition: Bool) {
            guard condition, firedOn[moment] != day else { return }
            firedOn[moment] = day
            events.append(.moment(moment))
        }
        fire(.morning, when: minute >= 5 * 60 && minute < 11 * 60)
        fire(.lunch, when: minute >= 12 * 60 + 30 && minute < 13 * 60 + 30)
        fire(.lateNight, when: coding && minute >= lateNightStart)
        fire(.fridayAfternoon, when: c.weekday == 6 && minute >= 15 * 60 && minute < 19 * 60)
        return events
    }
}
