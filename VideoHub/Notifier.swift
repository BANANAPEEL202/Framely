import AppKit
import UserNotifications

/// Posts job notifications and handles the "Reveal in Finder" action.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private static let revealAction = "REVEAL_IN_FINDER"
    private static let jobCategory = "JOB_DONE"

    private var available = false

    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let reveal = UNNotificationAction(identifier: Self.revealAction, title: "Reveal in Finder")
        let category = UNNotificationCategory(
            identifier: Self.jobCategory, actions: [reveal], intentIdentifiers: [])
        center.setNotificationCategories([category])
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            self.available = granted
        }
    }

    func jobDone(sourceName: String, output: URL, sizeText: String) {
        post(title: "\(sourceName) done",
             body: "\(output.lastPathComponent) — \(sizeText)",
             outputPath: output.path)
    }

    func jobFailed(sourceName: String, message: String) {
        post(title: "\(sourceName) failed",
             body: message.split(separator: "\n").last.map(String.init) ?? message,
             outputPath: nil)
    }

    private func post(title: String, body: String, outputPath: String?) {
        guard available else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let outputPath {
            content.categoryIdentifier = Self.jobCategory
            content.userInfo = ["outputPath": outputPath]
        }
        let request = UNNotificationRequest(
            identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // Show banners even while the app is frontmost.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let path = response.notification.request.content.userInfo["outputPath"] as? String
        else { return }
        // Reveal on both the action button and a plain click on the banner.
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
