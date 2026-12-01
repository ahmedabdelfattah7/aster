import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement

// MARK: - Global shortcuts

/// Global shortcuts (⌃⌥ + key). Carbon hot keys need no Accessibility
/// permission, unlike event taps.
enum Shortcut: UInt32, CaseIterable {
    case say = 1, remind, notes, autonomous, doNotDisturb, floating, stage

    var keyCode: UInt32 {
        switch self {
        case .say: UInt32(kVK_Space)
        case .remind: UInt32(kVK_ANSI_R)
        case .notes: UInt32(kVK_ANSI_N)
        case .autonomous: UInt32(kVK_ANSI_A)
        case .doNotDisturb: UInt32(kVK_ANSI_D)
        case .floating: UInt32(kVK_ANSI_F)
        case .stage: UInt32(kVK_ANSI_T)
        }
    }

    var display: String {
        switch self {
        case .say: "⌃⌥Space"
        case .remind: "⌃⌥R"
        case .notes: "⌃⌥N"
        case .autonomous: "⌃⌥A"
        case .doNotDisturb: "⌃⌥D"
        case .floating: "⌃⌥F"
        case .stage: "⌃⌥T"
        }
    }

    var title: String {
        switch self {
        case .say: "Say something"
        case .remind: "Next reminder"
        case .notes: "Open notes file"
        case .autonomous: "Toggle autonomous mode"
        case .doNotDisturb: "Do Not Disturb (1 hour)"
        case .floating: "Toggle floating companion"
        case .stage: "Open / fold the Touch Bar stage"
        }
    }
}

final class HotKeys {
    private var refs: [EventHotKeyRef] = []
    private var handlers: [UInt32: () -> Void] = [:]
    private var eventHandler: EventHandlerRef?
    private static let signature: OSType = 0x4153_5452 // 'ASTR'

    func register(_ shortcut: Shortcut, handler: @escaping () -> Void) {
        installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: shortcut.rawValue)
        let status = RegisterEventHotKey(shortcut.keyCode, UInt32(controlKey | optionKey), id,
                                         GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs.append(ref)
            handlers[shortcut.rawValue] = handler
        }
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        handlers.removeAll()
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let hotKeys = Unmanaged<HotKeys>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { hotKeys.handlers[id.id]?() }
            return noErr
        }, 1, &spec, me, &eventHandler)
    }
}

// MARK: - Permissions

enum Permissions {
    /// Accessibility is only needed for the optional stage Esc button.
    static func accessibilityTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    static func openAutomationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }

    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

// MARK: - Launch at login

enum LaunchAtLogin {
    /// Only works when running from a real .app bundle.
    static var isAvailable: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    static var isEnabled: Bool {
        isAvailable && SMAppService.mainApp.status == .enabled
    }

    /// For logs and Settings: enabled / notRegistered / requiresApproval / notFound.
    static var statusText: String {
        guard isAvailable else { return "unavailable (not running from an .app)" }
        switch SMAppService.mainApp.status {
        case .enabled: return "enabled"
        case .notRegistered: return "off"
        case .requiresApproval: return "waiting for approval in System Settings → General → Login Items"
        case .notFound: return "not found"
        @unknown default: return "unknown"
        }
    }

    /// Registers Aster (the copy that's running now) as a login item.
    /// Returns an error message, or nil on success.
    static func set(_ enabled: Bool) -> String? {
        guard isAvailable else { return "Run Aster from its .app bundle to enable this." }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
