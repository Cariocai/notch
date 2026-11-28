import Foundation

/// 自动把 notch-bridge 插件安装到稳定目录并注册进 DSH profile。
/// 对齐 Vibe Island 的做法：app 自己管理插件，不依赖源码目录。
enum DshPluginInstaller {
    private static let blockStart = "# <<< notch-bridge managed block >>>"
    private static let blockEnd = "# <<< end notch-bridge managed block >>>"

    private static var pluginDir: String {
        NSHomeDirectory() + "/Library/Application Support/Notch/dsh-plugin"
    }
    private static var pluginPath: String { pluginDir + "/index.js" }
    private static var patchPath: String {
        NSHomeDirectory() + "/.dsh/profiles/desktop/cordis.patch.yml"
    }

    /// App 启动时调用。失败静默（fail-open，不影响主功能）。
    static func installIfNeeded() {
        guard let jsURL = Bundle.main.url(forResource: "index", withExtension: "js"),
              let pkgURL = Bundle.main.url(forResource: "package", withExtension: "json") else {
            // 开发调试（swift run）时 bundle 没资源，退回源码目录。
            installFromSourceFallback()
            return
        }
        do {
            try FileManager.default.createDirectory(atPath: pluginDir, withIntermediateDirectories: true)
            let js = try Data(contentsOf: jsURL)
            let pkg = try Data(contentsOf: pkgURL)
            // 仅当内容变化才写，避免无谓的 mtime 变动导致 DSH 反复重载。
            writeIfChanged(js, to: pluginPath)
            writeIfChanged(pkg, to: pluginDir + "/package.json")
            registerInPatch()
        } catch {
            // 静默失败
        }
    }

    /// 开发态：从已知的源码位置复制（仅当 bundle 无资源时）。
    private static func installFromSourceFallback() {
        let candidates = [
            NSHomeDirectory() + "/Desktop/work/.worktrees/notification-island/notification-island/plugin-notch-bridge",
            "/Users/dxcai/Desktop/work/.worktrees/notification-island/notification-island/plugin-notch-bridge",
        ]
        guard let src = candidates.first(where: { FileManager.default.fileExists(atPath: $0 + "/index.js") }) else { return }
        do {
            try FileManager.default.createDirectory(atPath: pluginDir, withIntermediateDirectories: true)
            if let js = try? Data(contentsOf: URL(fileURLWithPath: src + "/index.js")) {
                writeIfChanged(js, to: pluginPath)
            }
            if let pkg = try? Data(contentsOf: URL(fileURLWithPath: src + "/package.json")) {
                writeIfChanged(pkg, to: pluginDir + "/package.json")
            }
            registerInPatch()
        } catch { /* 静默 */ }
    }

    private static func writeIfChanged(_ data: Data, to path: String) {
        if let old = try? Data(contentsOf: URL(fileURLWithPath: path)), old == data { return }
        try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    /// 在 cordis.patch.yml 中写入/更新 notch-bridge managed block。
    private static func registerInPatch() {
        let fm = FileManager.default
        let block = """
        \(blockStart)
        - insert:
            - id: notch-bridge
              name: \(pluginPath)
        \(blockEnd)
        """
        let existing = (try? String(contentsOfFile: patchPath, encoding: .utf8)) ?? ""
        var updated = existing
        if let startRange = existing.range(of: blockStart),
           let endRange = existing.range(of: blockEnd),
           startRange.lowerBound <= endRange.lowerBound {
            updated.replaceSubrange(startRange.lowerBound..<endRange.upperBound, with: block)
        } else {
            // 没有 block：追加（前面补换行）。
            updated = existing.isEmpty ? block : existing.trimmingTrailingNewlines + "\n" + block + "\n"
        }
        if updated == existing { return }
        // 先备份一次（仅首次）。
        let backup = patchPath + ".notch-backup"
        if !fm.fileExists(atPath: backup) {
            try? existing.write(toFile: backup, atomically: true, encoding: .utf8)
        }
        try? updated.write(toFile: patchPath, atomically: true, encoding: .utf8)
    }
}

private extension String {
    var trimmingTrailingNewlines: String {
        var s = self
        while s.hasSuffix("\n") { s.removeLast() }
        return s
    }
}
