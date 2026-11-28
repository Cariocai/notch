import Foundation
import AppKit
import ApplicationServices

struct DiagnosticItem: Identifiable {
    let id: String
    let title: String
    let ok: Bool
    let detail: String
    let settingsURL: String?
}

enum Diagnostics {
    static func checkAll() -> [DiagnosticItem] {
        [
            accessibility(),
            fullDiskAccess(),
            hookSocket(),
            agentHooks(),
            widgetChannel()
        ]
    }

    private static func accessibility() -> DiagnosticItem {
        let ok = AXIsProcessTrusted()
        return DiagnosticItem(
            id: "ax", title: "辅助功能",
            ok: ok, detail: ok ? "已授权 · 可读取角标" : "未授权 · 角标数字不可用",
            settingsURL: Config.accessibilitySettingsURL
        )
    }

    private static func fullDiskAccess() -> DiagnosticItem {
        let path = NotificationReader.dbWALPath.replacingOccurrences(of: "/db-wal", with: "/db")
        // 实际读一个字节，比 isReadableFile 更准（后者只看权限位，TCC 拦截时仍返回 true）。
        let ok = (try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)) != nil
        return DiagnosticItem(
            id: "fda", title: "完全磁盘访问",
            ok: ok, detail: ok ? "已授权 · 可读取通知内容" : "未授权 · 通知列表/实时刷新不可用",
            settingsURL: NotificationReader.fullDiskAccessURL
        )
    }

    private static func hookSocket() -> DiagnosticItem {
        let ok = FileManager.default.fileExists(atPath: HookServer.socketPath)
        return DiagnosticItem(
            id: "socket", title: "Hook 服务",
            ok: ok, detail: ok ? "运行中 · 可接收会话事件" : "未启动 · 重启 App 后重试",
            settingsURL: nil
        )
    }

    private static func agentHooks() -> DiagnosticItem {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let specs: [(String, String, String)] = [
            ("claude", "\(home)/.claude/settings.json", "NOTCH_SOURCE=claude"),
            ("codex", "\(home)/.codex/hooks.json", "NOTCH_SOURCE=codex"),
            ("qoder", "\(home)/.qoder/settings.json", "NOTCH_SOURCE=qoder"),
            ("workbuddy", "\(home)/.workbuddy/settings.json", "NOTCH_SOURCE=workbuddy"),
            ("codebuddy", "\(home)/.codebuddy/settings.json", "NOTCH_SOURCE=codebuddy")
        ]
        let installed = specs.filter { _, path, marker in
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return false }
            return text.contains(marker)
        }.map { $0.0 }
        return DiagnosticItem(
            id: "hooks", title: "Agent Hook",
            ok: !installed.isEmpty,
            detail: installed.isEmpty ? "未安装 · 去 AI 会话区安装" : "已装：\(installed.joined(separator: ", "))",
            settingsURL: nil
        )
    }

    private static func widgetChannel() -> DiagnosticItem {
        let ok = FileManager.default.fileExists(atPath: WidgetSnapshot.bridgeURL.path)
        return DiagnosticItem(
            id: "widget", title: "Widget 通道",
            ok: ok, detail: ok ? "已连通 · 桌面组件可读取" : "未连通 · 稍后自动重试",
            settingsURL: nil
        )
    }
}
