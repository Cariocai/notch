import Foundation
import Combine

final class NotificationPanelState: ObservableObject {
    @Published var items: [NotificationItem] = []
    @Published var loaded = false
    @Published var expanded: Set<String> = []
    @Published var searchText: String = ""
    @Published var expandedSessionID: String? = nil
    @Published var showNotificationsExpanded: Bool = false
    @Published var showArchived: Bool = false
    @Published var showUsage: Bool = false

    func clearAll() { items.removeAll() }

    func toggle(_ bundleID: String) {
        if expanded.contains(bundleID) { expanded.remove(bundleID) }
        else { expanded.insert(bundleID) }
    }
}

struct NotificationItem: Identifiable, Equatable {
    let uuid: String
    let bundleID: String
    let title: String
    let subtitle: String
    let body: String
    let deliveredAt: Date

    var id: String { uuid }

    var displayTitle: String {
        [title, subtitle].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

enum NotificationReader {
    static let fullDiskAccessURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"

    static let dbDir = NSHomeDirectory() +
        "/Library/Group Containers/group.com.apple.usernoted/db2"
    static var dbWALPath: String { dbDir + "/db-wal" }

    /// 通知库是否可读（用于区分"没通知"和"需授权"）。
    static var isDBReadable: Bool {
        (try? Data(contentsOf: URL(fileURLWithPath: dbDir + "/db"), options: .mappedIfSafe)) != nil
    }
    /// 已读通知 UUID，存 UserDefaults，跨启动保持。
    private static let readKey = "readNotificationUUIDs"
    static var readUUIDs: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: readKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: readKey) }
    }
    static func markRead(_ uuids: [String]) {
        var set = readUUIDs
        set.formUnion(uuids)
        readUUIDs = set
    }
    static func clearRead() { UserDefaults.standard.removeObject(forKey: readKey) }

    static let appleEpochOffset: TimeInterval = 978_307_200

    /// 用系统 sqlite3 CLI 读取通知库，避免给 App 链接 SQLite3 动态库。
    /// usernoted 持有库并通过 WAL 持续写入，原地只读可能读到不一致状态，
    /// 因此把 db/-wal/-shm 拷到临时目录做快照再查（与开源实现一致）。
    /// macOS 未公开这个库的结构；读不到时返回空数组并记日志，不崩溃。
    static func recent(limit: Int = 60) -> [NotificationItem] {
        let fm = FileManager.default
        let dbPath = dbDir + "/db"
        guard fm.isReadableFile(atPath: dbPath) else {
            Log.warn("通知库不可读，需完全磁盘访问权限: \(dbPath)")
            return []
        }

        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ni-notif-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        do {
            try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            for name in ["db", "db-wal", "db-shm"] {
                let src = URL(fileURLWithPath: dbDir).appendingPathComponent(name)
                guard fm.fileExists(atPath: src.path) else { continue }
                try fm.copyItem(at: src, to: tmp.appendingPathComponent(name))
            }
        } catch {
            Log.warn("通知库快照失败: \(error.localizedDescription)")
            return []
        }

        let sql = """
        select hex(r.uuid), hex(r.data), r.delivered_date, a.identifier
        from record r left join app a on a.app_id = r.app_id
        where r.delivered_date is not null
        order by r.delivered_date desc limit \(limit);
        """
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        task.arguments = ["-separator", "\t", tmp.appendingPathComponent("db").path, sql]
        let out = Pipe()
        task.standardOutput = out
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
        } catch {
            Log.warn("sqlite3 启动失败: \(error.localizedDescription)")
            return []
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0,
              let text = String(data: data, encoding: .utf8) else {
            Log.warn("通知库查询失败，退出码 \(task.terminationStatus)")
            return []
        }

        let alreadyRead = readUUIDs
        return text.split(separator: "\n").compactMap { line in
            let cols = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard cols.count >= 4 else { return nil }
            let fields = parse(payload: hexToData(String(cols[1])))
            let uuidData = hexToData(String(cols[0]))
            guard uuidData.count == 16 else { return nil }
            let uuid = NSUUID(uuidBytes: [UInt8](uuidData)).uuidString
            guard !alreadyRead.contains(uuid) else { return nil }
            let bundleID = String(cols[3])
            guard !uuid.isEmpty, !bundleID.isEmpty else { return nil }
            let seconds = (Double(String(cols[2])) ?? 0) + appleEpochOffset
            return NotificationItem(
                uuid: uuid,
                bundleID: bundleID,
                title: fields.title,
                subtitle: fields.subtitle,
                body: fields.body,
                deliveredAt: Date(timeIntervalSince1970: seconds)
            )
        }
    }

    private static func hexToData(_ hex: String) -> Data {
        var data = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            guard let byte = UInt8(hex[index..<next], radix: 16) else { break }
            data.append(byte)
            index = next
        }
        return data
    }

    private struct Fields {
        var title = ""
        var subtitle = ""
        var body = ""
    }

    /// data 列是二进制 plist（经 hex 导出再还原），req 字典里 titl/subt/body 对应标题/副标题/正文。
    private static func parse(payload: Data) -> Fields {
        var f = Fields()
        guard let root = try? PropertyListSerialization.propertyList(
            from: payload, options: [], format: nil
        ) as? [String: Any] else { return f }
        guard let req = root["req"] as? [String: Any] else { return f }
        f.title = string(req["titl"])
        f.subtitle = string(req["subt"])
        f.body = string(req["body"])
        return f
    }

    private static func string(_ value: Any?) -> String {
        if let s = value as? String { return s }
        guard let array = value as? [Any] else { return "" }
        for candidate in [array.count > 1 ? array[1] : nil, array.first] {
            if let s = candidate as? String, !s.isEmpty { return s }
        }
        return ""
    }
}
