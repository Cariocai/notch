import Foundation

struct WeChatAdapter: AppAdapter {
    let source: NotificationSource = .wechat

    func fetch() async -> UnreadValue {
        MenuBarBadgeReader.unread(for: Config.wechatBundleID)
    }
}
