import Foundation

struct DingTalkAdapter: AppAdapter {
    let source: NotificationSource = .dingtalk

    func fetch() async -> UnreadValue {
        MenuBarBadgeReader.unread(for: Config.dingBundleID)
    }
}
