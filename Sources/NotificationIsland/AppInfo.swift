import Foundation
import AppKit

/// 按 bundle id 查真实 app 名称和图标，用于通知分组显示。
enum AppInfo {
    static func displayName(for bundleID: String) -> String {
        guard let url = appURL(for: bundleID) else {
            return (bundleID as NSString).lastPathComponent
        }
        if let bundle = Bundle(url: url) {
            if let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !name.isEmpty {
                return name
            }
            if let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String, !name.isEmpty {
                return name
            }
        }
        return (url.lastPathComponent as NSString).deletingPathExtension
    }

    static func icon(for bundleID: String) -> NSImage? {
        guard let url = appURL(for: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    /// 打开该通知来源的应用（已在运行则置前，否则拉起）。
    static func openApp(_ bundleID: String) {
        guard let url = appURL(for: bundleID) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    private static func appURL(for bundleID: String) -> URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return url
        }
        // 通知库里的 identifier 可能是小写或带前缀，做一次大小写不敏感匹配。
        let lower = bundleID.lowercased()
        return NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier?.lowercased() == lower
        }?.bundleURL
    }
}
