import Foundation
import AppKit
import ApplicationServices

/// 点击面板里的通知，跳到原应用对应位置。
/// 做法借鉴开源项目 nonja：打开通知中心，按 UUID 找到真实通知元素并 AXPress，
/// 这样走的是系统原本的跳转逻辑；找不到则只启动应用。
@MainActor
enum NotificationOpener {
    private static var lastTask: Task<Void, Never>?

    /// 点击调用，立即返回，操作排队执行（避免连续点击导致通知中心开闭冲突）。
    static func openInBackground(_ item: NotificationItem) {
        let previous = lastTask
        lastTask = Task {
            await previous?.value
            await open(item)
        }
    }

    private static func open(_ item: NotificationItem) async {
        if await press(uuid: item.uuid) { return }
        launch(bundleID: item.bundleID)
    }

    private static func press(uuid: String) async -> Bool {
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(
                withBundleIdentifier: "com.apple.notificationcenterui"
              ).first else { return false }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        clickClock()  // 打开通知中心
        defer { clickClock() }  // 无论成败都关闭（Escape 会因焦点已转移而失效）

        for _ in 0..<40 {
            if let target = find(uuid: uuid, in: axApp) {
                AXUIElementPerformAction(target, kAXPressAction as CFString)
                try? await Task.sleep(for: .milliseconds(400))
                return true
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    private static func find(uuid: String, in root: AXUIElement, depth: Int = 0) -> AXUIElement? {
        if depth > 12 { return nil }
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(root, kAXIdentifierAttribute as CFString, &value) == .success,
           let id = value as? String, id.caseInsensitiveCompare(uuid) == .orderedSame {
            return root
        }
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXChildrenAttribute as CFString, &kids) == .success,
              let children = kids as? [AXUIElement] else { return nil }
        for child in children {
            if let hit = find(uuid: uuid, in: child, depth: depth + 1) { return hit }
        }
        return nil
    }

    /// 菜单栏时钟没有公开 API，用 AppleScript 按 AXIdentifier 找（语言无关）。
    private static let clockScript = """
        tell application "System Events" to tell process "ControlCenter"
            repeat with m in (every menu bar item of menu bar 1)
                try
                    if value of attribute "AXIdentifier" of m is "com.apple.menuextra.clock" then
                        click m
                        return
                    end if
                end try
            end repeat
            click (first menu bar item of menu bar 1 whose description is "时钟" or description is "Clock")
        end tell
        """

    private static func clickClock() {
        guard let script = NSAppleScript(source: clockScript) else { return }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
    }

    private static func launch(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
