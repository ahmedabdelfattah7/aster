import AppKit
import AsterAlerts
import UserNotifications
import os

/// macOS notifications (with sound) for alerts, with a "Done" button right
/// in the notification. Delivered immediately when Aster's timer says an
/// alert is due — nothing is sent anywhere.
final class AlertNotifier: NSObject, UNUserNotificationCenterDelegate {
    var onDone: ((String) -> Void)?
    var onOpen: ((String) -> Void)?

    private var center: UNUserNotificationCenter?
    private static let category = "ASTER_ALERT"
    private static let doneAction = "DONE"

    /// UserNotifications only works from a real .app bundle.
    func start() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let done = UNNotificationAction(identifier: Self.doneAction, title: "Done ✓", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [done], intentIdentifiers: [])])
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Logger(subsystem: "dev.aster.companion", category: "alerts").info("Notifications allowed: \(granted)")
        }
        self.center = center
    }

    func post(_ inst: AlertInstance, showIndex: Int) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = inst.alert.label
        let repeats = inst.shows.count - 1
        if showIndex > 0 { content.subtitle = "تذكير \(showIndex) من \(repeats)" }
        content.sound = .default
        content.categoryIdentifier = Self.category
        content.threadIdentifier = inst.alert.id
        content.userInfo = ["alertKey": inst.key]
        center.add(UNNotificationRequest(identifier: "\(inst.key)#\(showIndex)", content: content, trigger: nil))
    }

    /// Removes an alert's notifications from Notification Center.
    func clear(key: String) {
        guard let center else { return }
        center.getDeliveredNotifications { delivered in
            let ids = delivered.map(\.request.identifier).filter { $0.hasPrefix(key + "#") }
            center.removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    // Show banners + sound even while Aster is the active app.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let key = response.notification.request.content.userInfo["alertKey"] as? String
        let action = response.actionIdentifier
        DispatchQueue.main.async { [weak self] in
            guard let key else { return }
            if action == Self.doneAction { self?.onDone?(key) } else { self?.onOpen?(key) }
        }
        completionHandler()
    }
}
