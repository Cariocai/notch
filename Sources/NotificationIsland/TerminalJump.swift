import Foundation
import AppKit

/// 跳回 AI 会话所在终端。优先用 TTY 让终端激活对应窗口/tab，否则激活应用。
enum TerminalJump {
    /// 按会话来源跳回：DSH 是桌面 App，直接激活；CLI 会话按 TTY 跳回终端。
    static func jump(_ session: AISession) {
        if session.tool == "dsh" {
            activateBundle("com.deepseek.dsh")
            return
        }
        if let tty = session.tty {
            focusTTY(tty, app: session.terminalApp)
        } else if let app = session.terminalApp {
            activate(app)
        }
    }

    /// 按 bundle id 激活应用（DSH 等桌面 App 用）。
    static func activateBundle(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    private static func activate(_ name: String) {
        // TERM_PROGRAM 的实际值（Apple_Terminal / iTerm.app / Ghostty…）→ bundle id。
        let map = [
            "Apple_Terminal": "com.apple.Terminal", "Terminal": "com.apple.Terminal",
            "iTerm.app": "com.googlecode.iterm2", "iTerm": "com.googlecode.iterm2",
            "iTerm2": "com.googlecode.iterm2", "Ghostty": "com.mitchellh.ghostty",
            "WezTerm": "com.github.wez.wezterm", "Alacritty": "org.alacritty",
            "kitty": "net.kovidgoyal.kitty", "vscode": "com.microsoft.VSCode",
            "Qoder": "com.qoder.app", "Cursor": "com.todesktop.230313mzl4w4u92",
            "Otty": "io.appmakes.otty", "otty": "io.appmakes.otty"
        ]
        let bid = map[name] ?? name
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
    }

    /// 用 AppleScript / CLI 让终端激活指定 TTY 的窗口。各终端脚本不同，失败则只激活应用。
    private static func focusTTY(_ tty: String, app: String?) {
        let name = app ?? "Terminal"
        let script: String
        if name.contains("iTerm") {
            script = """
            tell application "iTerm"
                activate
                repeat with w in windows
                    repeat with t in tabs of w
                        if (tty of t) is "\(tty)" then
                            select w
                            select t
                            return
                        end if
                    end repeat
                end repeat
            end tell
            """
        } else if name.lowercased().contains("kitty") {
            // Kitty：需要开启 Remote Control，用 kitty @ focus-window 精确跳转。
            runShell("/opt/homebrew/bin/kitty @ focus-window --match tty:\(tty)") { activate(name) }
            return
        } else if name.lowercased().contains("ghostty") {
            script = """
            tell application "Ghostty"
                activate
            end tell
            """
        } else if name.lowercased().contains("wezterm") {
            runShell("/opt/homebrew/bin/wezterm cli activate-tab --tab-id 0") { activate(name) }
            return
        } else {
            script = """
            tell application "Terminal"
                activate
                repeat with w in windows
                    repeat with t in tabs of w
                        if (tty of t) is "\(tty)" then
                            set frontmost of w to true
                            set selected tab of w to t
                            return
                        end if
                    end repeat
                end repeat
            end tell
            """
        }
        guard let s = NSAppleScript(source: script) else { activate(name); return }
        var err: NSDictionary?
        let res = s.executeAndReturnError(&err)
        if err != nil || res == nil { activate(name) }
    }

    private static func runShell(_ command: String, onFail: () -> Void) {
        let task = Process()
        task.launchPath = "/bin/bash"
        task.arguments = ["-lc", command]
        do {
            try task.run()
            task.waitUntilExit()
            if task.terminationStatus != 0 { onFail() }
        } catch {
            onFail()
        }
    }
}
