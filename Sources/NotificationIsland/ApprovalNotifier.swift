import Foundation
import UserNotifications

/// AI 审批到来时弹系统通知横幅。LSUIElement 也能发本地通知。
enum ApprovalNotifier {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func notify(tool: String, detail: String) {
        let content = UNMutableNotificationContent()
        content.title = "AI 等待审批"
        content.body = "\(tool): \(detail)"
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "notch-approval-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
