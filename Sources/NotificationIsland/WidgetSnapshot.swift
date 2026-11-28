import Foundation

// 主 App 与 Widget 之间传输的最小快照。Widget 是沙盒进程且无辅助功能权限，
// 只能读这份 JSON；AX 采集和进程枚举都留在主 App 里。
struct WidgetSnapshot: Codable, Equatable, Sendable {
    let wechat: Int
    let aiSession: Int
    let dingtalk: Int
    var aiActive: Int?
    var aiPending: Int?
    let savedAt: Date

    static let shared = WidgetSnapshot(wechat: 0, aiSession: 0, dingtalk: 0, aiActive: 0, aiPending: 0, savedAt: Date.distantPast)

    // App Group 共享容器。主 App 无法直接写 widget 自己的容器（TCC 保护），
    // 必须用两边都声明了 application-groups entitlement 的共享目录。
    static let groupID = "NILOCALTEAM.com.local.notification-island"

    // 单元测试进程没有 App Group entitlement，containerURL 会返回 nil，
    // 且 Group Containers 目录连手动 mkdir 都被 TCC 拒绝。允许测试注入临时 URL
    // 来验证 save/load 逻辑；真实运行时始终为 nil。
    static var fileURLOverride: URL?

    // 沙盒 widget 与（可能非沙盒的）主 App 之间没有单一可靠通道：
    //   - App Group 容器：仅当主 App 也沙盒化且双方声明同一 group 时可写
    //   - /Users/Shared：沙盒默认**不可**读，需 widget 侧临时例外只读权限
    // 因此同时写多处、读时依次尝试，任一通道可用即可，不依赖外部验证假设。
    static let bridgeURL = URL(fileURLWithPath: "/Users/Shared/notification-island-snapshot.json")

    /// 主 App 侧的通道遥测落点。主 App 非沙盒，写这里一定成功，
    /// 便于在终端直接读取、确认每个通道的真实结果。
    static let diagURL = URL(fileURLWithPath: "/Users/Shared/notification-island-app-diag.json")

    static var candidateURLs: [URL] {
        if let override = fileURLOverride { return [override] }
        var urls: [URL] = []
        if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
            urls.append(container.appendingPathComponent("snapshot.json"))
        }
        urls.append(bridgeURL)
        return urls
    }

    static var fileURL: URL { candidateURLs.first ?? bridgeURL }

    static func load() -> WidgetSnapshot {
        if let data = groupDefaults?.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) {
            return decoded
        }
        for url in candidateURLs {
            guard let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { continue }
            return decoded
        }
        return .shared
    }

    static let defaultsKey = "widgetSnapshot"
    static var groupDefaults: UserDefaults? { UserDefaults(suiteName: groupID) }

    /// 是否运行在沙盒里（沙盒进程会带 APP_SANDBOX_CONTAINER_ID）。
    static var isSandboxed: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }

    @discardableResult
    func save() -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        let fm = FileManager.default
        var report: [[String: Any]] = []

        func note(_ name: String, ok: Bool, detail: String) {
            report.append(["channel": name, "ok": ok, "detail": detail])
        }

        // 通道 1：App Group UserDefaults。
        // 注意：非沙盒主 App 写 ~/Library/Preferences/<suite>.plist，
        // 沙盒 widget 读 Group Containers/<suite>/Library/Preferences/，两边不通用。
        var udOK = false
        if let ud = Self.groupDefaults {
            ud.set(data, forKey: Self.defaultsKey)
            udOK = ud.synchronize()
            note("groupUD", ok: udOK, detail: udOK ? "synced" : "synchronize() false")
        } else {
            note("groupUD", ok: false, detail: "UserDefaults(suiteName:) nil")
        }

        // 通道 2：明文 JSON 到 ~/Library/Preferences
        let plain = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/notification-island-snapshot.json")
        do {
            try data.write(to: plain, options: .atomic)
            note("prefsPlain", ok: true, detail: plain.path)
        } catch {
            note("prefsPlain", ok: false, detail: "\((error as NSError).code): \(error.localizedDescription)")
        }

        // 通道 3/4：文件兜底（App Group 容器 / /Users/Shared 桥接）
        for url in Self.candidateURLs {
            do {
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            } catch {
                note("mkdir:\(url.lastPathComponent)", ok: false,
                     detail: "\((error as NSError).code): \(error.localizedDescription)")
                continue
            }
            do {
                try data.write(to: url, options: .atomic)
                note("file:\(url.path)", ok: true, detail: "\(data.count)B")
            } catch {
                note("file:\(url.path)", ok: false,
                     detail: "\((error as NSError).code): \(error.localizedDescription)")
            }
        }

        // 写遥测（best effort，不影响主流程）
        let diag: [String: Any] = [
            "at": ISO8601DateFormatter().string(from: Date()),
            "sandboxed": Self.isSandboxed,
            "groupContainerURL": fm.containerURL(forSecurityApplicationGroupIdentifier: Self.groupID)?.path ?? "nil",
            "channels": report
        ]
        if let d = try? JSONSerialization.data(withJSONObject: diag, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: Self.diagURL, options: .atomic)
        }

        return report.contains { ($0["ok"] as? Bool) == true }
    }

    var isStale: Bool { Date().timeIntervalSince(savedAt) > 900 }
}
