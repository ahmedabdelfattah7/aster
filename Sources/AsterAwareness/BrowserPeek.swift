import AppKit
import CoreServices

/// OPT-IN. Asks the frontmost browser for the active tab's URL via AppleScript
/// and keeps only the hostname, which is matched against a small local list
/// (youtube.com → "disappointed"). Nothing is stored or sent anywhere.
///
/// Needs macOS Automation permission per browser. Aster never triggers that
/// prompt on its own — only when you press "Allow…" in Settings.
public final class BrowserPeek {
    public enum Permission: String {
        case allowed, denied, notDetermined, notRunning, unsupported
    }

    public static let supported: [String: String] = {
        let chromium = "return URL of active tab of front window"
        return [
            "com.apple.Safari": "return URL of front document",
            "com.apple.SafariTechnologyPreview": "return URL of front document",
            "com.google.Chrome": chromium,
            "com.google.Chrome.canary": chromium,
            "com.brave.Browser": chromium,
            "com.microsoft.edgemac": chromium,
            "com.vivaldi.Vivaldi": chromium,
            "company.thebrowser.Browser": chromium,
            "com.operasoftware.Opera": chromium,
        ]
    }()

    private let queue = DispatchQueue(label: "dev.aster.browserpeek", qos: .utility)
    private var busy = false

    public init() {}

    public static func isSupported(_ bundleID: String) -> Bool { supported[bundleID] != nil }

    /// Fetches the host of the active tab, *only if permission was already
    /// granted*. Calls back on the main queue.
    public func currentHost(bundleID: String, completion: @escaping (String?) -> Void) {
        guard let body = Self.supported[bundleID], !busy else { completion(nil); return }
        busy = true
        queue.async { [weak self] in
            var host: String?
            if Self.permission(for: bundleID, ask: false) == .allowed {
                let source = "tell application id \"\(bundleID)\" to \(body)"
                var error: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
                if let string = result?.stringValue, let url = URL(string: string) {
                    host = url.host
                }
            }
            DispatchQueue.main.async {
                self?.busy = false
                completion(host)
            }
        }
    }

    /// Checks (and with `ask: true`, requests) Automation permission.
    /// Blocks — call off the main thread.
    public static func permission(for bundleID: String, ask: Bool) -> Permission {
        guard supported[bundleID] != nil else { return .unsupported }
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return .unsupported }
        let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
        switch status {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notDetermined
        case OSStatus(procNotFound): return .notRunning
        default: return .notDetermined
        }
    }

    /// Installed & running browsers we can talk to.
    public static func runningSupportedBrowsers() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            guard let id = app.bundleIdentifier else { return false }
            return supported[id] != nil
        }
    }
}
