import AppKit
import IOKit

/// Answers two separate questions honestly:
///  1. Does this Mac physically have a Touch Bar? (IOKit)
///  2. Can an app stay visible in it while *another* app is frontmost?
///
/// (2) is only possible through private AppKit / DFRFoundation APIs (the same
/// ones used by MTMR, Pock and friends). Public `NSTouchBar` content is only
/// shown while its own app is frontmost — useless for a companion that
/// watches you work in Xcode. So: public API classes for building the bar,
/// private calls only for "system tray" presence, all looked up at runtime
/// and skipped if missing.
enum TouchBarSupport {
    struct Status {
        var hardware: Bool
        var hardwareSignal: String
        var systemTrayAPI: Bool
        var presentationMode: String
        var usable: Bool { hardware && systemTrayAPI }

        /// Touch Bar modes that hide the Control Strip (Aster lives there).
        var controlStripHidden: Bool {
            ["functionKeys", "app", "workflows", "spaces", "quickActions"].contains(presentationMode)
        }
    }

    static func detect() -> Status {
        let (hardware, signal) = detectHardware()
        return Status(hardware: hardware, hardwareSignal: signal, systemTrayAPI: privateAPIAvailable,
                      presentationMode: presentationMode())
    }

    // MARK: Hardware

    private static func detectHardware() -> (Bool, String) {
        // The Touch Bar's touch input surface (present on Intel T2 and Apple silicon models).
        let hid = [kIOPropertyMatchKey as String: ["Product": "TouchBarUserDevice"]] as CFDictionary
        if serviceExists(hid) { return (true, "IOKit: TouchBarUserDevice") }
        // The Touch Bar display driver on Apple silicon.
        if serviceExists(IOServiceNameMatching("dfr-drv")) { return (true, "IOKit: dfr-drv") }
        // Last resort: the TouchBarServer daemon only runs on Touch Bar Macs.
        let running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.apple.controlstrip" }
        if running { return (true, "ControlStrip process") }
        return (false, "No Touch Bar hardware found")
    }

    private static func serviceExists(_ matching: CFDictionary) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return false }
        IOObjectRelease(service)
        return true
    }

    private static func presentationMode() -> String {
        let value = CFPreferencesCopyAppValue("PresentationModeGlobal" as CFString, "com.apple.touchbar.agent" as CFString)
        return (value as? String) ?? "appWithControlStrip"
    }

    // MARK: Private API bridge

    private static let dfr = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/Versions/A/DFRFoundation", RTLD_NOW)

    private typealias PresenceFn = @convention(c) (CFString, Bool) -> Void
    private typealias CloseBoxFn = @convention(c) (Bool) -> Void
    private typealias PresentFn = @convention(c) (AnyObject, Selector, AnyObject, Int64, AnyObject) -> Void
    private typealias ObjectFn = @convention(c) (AnyObject, Selector, AnyObject) -> Void

    private static let presenceFn: PresenceFn? = dlsym(dfr, "DFRElementSetControlStripPresenceForIdentifier")
        .map { unsafeBitCast($0, to: PresenceFn.self) }
    private static let closeBoxFn: CloseBoxFn? = dlsym(dfr, "DFRSystemModalShowsCloseBoxWhenFrontMost")
        .map { unsafeBitCast($0, to: CloseBoxFn.self) }

    private static let presentSel = NSSelectorFromString("presentSystemModalTouchBar:placement:systemTrayItemIdentifier:")
    private static let minimizeSel = NSSelectorFromString("minimizeSystemModalTouchBar:")
    private static let dismissSel = NSSelectorFromString("dismissSystemModalTouchBar:")
    private static let addTraySel = NSSelectorFromString("addSystemTrayItem:")
    private static let removeTraySel = NSSelectorFromString("removeSystemTrayItem:")

    static var privateAPIAvailable: Bool {
        presenceFn != nil
            && class_getClassMethod(NSTouchBar.self, presentSel) != nil
            && class_getClassMethod(NSTouchBar.self, minimizeSel) != nil
            && class_getClassMethod(NSTouchBarItem.self, addTraySel) != nil
    }

    private static func callClass(_ cls: AnyClass, _ sel: Selector, _ arg: AnyObject) {
        guard let method = class_getClassMethod(cls, sel) else { return }
        let fn = unsafeBitCast(method_getImplementation(method), to: ObjectFn.self)
        fn(cls, sel, arg)
    }

    static func addSystemTrayItem(_ item: NSTouchBarItem) {
        callClass(NSTouchBarItem.self, addTraySel, item)
    }

    static func removeSystemTrayItem(_ item: NSTouchBarItem) {
        callClass(NSTouchBarItem.self, removeTraySel, item)
    }

    static func setControlStripPresence(_ identifier: NSTouchBarItem.Identifier, _ present: Bool) {
        presenceFn?(identifier.rawValue as CFString, present)
    }

    static func setShowsCloseBox(_ show: Bool) {
        closeBoxFn?(show)
    }

    /// placement 1 = use the full width (the Control Strip collapses).
    static func presentSystemModal(_ bar: NSTouchBar, trayIdentifier: NSTouchBarItem.Identifier, placement: Int64 = 1) {
        guard let method = class_getClassMethod(NSTouchBar.self, presentSel) else { return }
        let fn = unsafeBitCast(method_getImplementation(method), to: PresentFn.self)
        fn(NSTouchBar.self, presentSel, bar, placement, trayIdentifier.rawValue as NSString)
    }

    static func minimizeSystemModal(_ bar: NSTouchBar) {
        callClass(NSTouchBar.self, minimizeSel, bar)
    }

    static func dismissSystemModal(_ bar: NSTouchBar) {
        callClass(NSTouchBar.self, dismissSel, bar)
    }
}
