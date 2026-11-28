import Foundation
import AppKit

struct AppLauncher {
    // 胶囊从左到右：微信、AI 会话、钉钉。点击动作在这里写死，避免以后改顺序时错位。
    func openWeChat() { activate(Config.wechatBundleID) }
    func openAI() { activate(Config.aiBundleID) }
    func openDingTalk() { activate(Config.dingBundleID) }

    func activate(_ source: NotificationSource) {
        switch source {
        case .wechat: activate(Config.wechatBundleID)
        case .dingtalk: activate(Config.dingBundleID)
        case .aiSession: activate(Config.aiBundleID)
        }
    }

    private func activate(_ bundleID: String) {
        Log.info("胶囊点击: \(bundleID)")
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            Log.warn("应用未安装: \(bundleID)")
            return
        }
        // 菜单栏后台应用调用 NSRunningApplication.activate() 不会把目标窗口置前，
        // 看起来像点了没反应、仍停在 Qoder。openApplication(activates: true) 实测可靠。
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error { Log.warn("启动 \(bundleID) 失败: \(error.localizedDescription)") }
        }
    }
}
