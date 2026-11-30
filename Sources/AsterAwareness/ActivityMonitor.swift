import AppKit
import IOKit
import os

/// Privacy-friendly activity signals that need **no permissions**:
/// • frontmost app (NSWorkspace notifications — bundle ID only)
/// • seconds since last keyboard/mouse input (IOKit HIDIdleTime — a number,
///   never which keys)
/// • system sleep / wake
public final class ActivityMonitor {
    public var onEvent: ((AwarenessEvent) -> Void)?
    public private(set) var frontmost: AppInfo?
    public var trackSessions = true
    public var ownBundleID = Bundle.main.bundleIdentifier ?? "dev.aster.companion"

    private var idleTracker: IdleTracker
    private var sessions = SessionTracker()
    private var switches = SwitchTracker()
    private var moments = MomentTracker()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private let log = Logger(subsystem: "dev.aster.companion", category: "awareness")

    public init(idleThresholds: [Double] = [90, 300]) {
        idleTracker = IdleTracker(thresholds: idleThresholds)
    }

    public var codingMinutes: Int { sessions.minutes }

    public func setIdleThresholds(_ thresholds: [Double]) {
        idleTracker.thresholds = thresholds.sorted()
    }

    public func start() {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.activated(app)
        })
        observers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let info = Self.info(for: app)
            guard info.bundleID != self.ownBundleID else { return }
            self.onEvent?(.appLaunched(info))
        })
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.onEvent?(.systemWillSleep)
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.onEvent?(.systemDidWake)
        })
        if let app = NSWorkspace.shared.frontmostApplication {
            frontmost = Self.info(for: app)
            log.info("Frontmost at launch: \(self.frontmost?.bundleID ?? "?", privacy: .public)")
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.poll() }
        timer?.tolerance = 1.5
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
    }

    private func activated(_ app: NSRunningApplication) {
        let info = Self.info(for: app)
        guard info.bundleID != ownBundleID else { return }
        frontmost = info
        log.debug("Activated \(info.bundleID, privacy: .public) → \(info.kind.rawValue, privacy: .public)")
        onEvent?(.appActivated(info))
        if let rapid = switches.record(Date()) { onEvent?(rapid) }
    }

    private func poll() {
        let now = Date()
        let idle = Self.idleSeconds()
        for e in idleTracker.sample(idle: idle) { onEvent?(e) }
        if trackSessions {
            for e in sessions.sample(now: now, kind: frontmost?.kind, idle: idle) { onEvent?(e) }
        }
        for e in moments.sample(now: now, calendar: .current, active: idle < 60, coding: frontmost?.kind.isCoding ?? false) {
            onEvent?(e)
        }
    }

    public static func info(for app: NSRunningApplication) -> AppInfo {
        let id = app.bundleIdentifier ?? "unknown"
        return AppInfo(bundleID: id, name: app.localizedName ?? id, kind: AppCatalog.kind(forBundleID: id))
    }

    /// Seconds since the last HID event, from IOKit's IOHIDSystem. Requires no
    /// Accessibility / Input Monitoring permission.
    public static func idleSeconds() -> Double {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"), &iterator) == KERN_SUCCESS else { return 0 }
        defer { IOObjectRelease(iterator) }
        let entry = IOIteratorNext(iterator)
        guard entry != 0 else { return 0 }
        defer { IOObjectRelease(entry) }
        guard let value = IORegistryEntryCreateCFProperty(entry, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() else { return 0 }
        if let number = value as? NSNumber { return number.doubleValue / 1_000_000_000 }
        if let data = value as? Data, data.count >= 8 {
            let ns = data.withUnsafeBytes { $0.load(as: UInt64.self) }
            return Double(ns) / 1_000_000_000
        }
        return 0
    }
}
