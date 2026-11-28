import WidgetKit
import SwiftUI

struct WidgetSnapshotFile: Codable {
    let wechat: Int
    let aiSession: Int
    let dingtalk: Int
    let savedAt: Date
    var aiActive: Int?
    var aiPending: Int?
}

struct UnreadEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshotFile?
    let diag: [String]
    /// 数据距今秒数，用于判断主 App 是否仍在持续刷新（而不是卡在首刷）。
    let ageSeconds: Int?
}

struct NotificationIslandProvider: TimelineProvider {
    private let groupID = "NILOCALTEAM.com.local.notification-island"

    private func probe() -> (WidgetSnapshotFile?, [String], Int?) {
        let decoder = JSONDecoder()
        var diag: [String] = []
        var age: Int?

        func accept(_ data: Data, _ tag: String) -> (WidgetSnapshotFile, Int)? {
            guard let d = try? decoder.decode(WidgetSnapshotFile.self, from: data) else {
                diag.append("\(tag):badfmt")
                return nil
            }
            let secs = Int(Date().timeIntervalSince(d.savedAt))
            diag.append("\(tag):ok")
            return (d, secs)
        }

        // 1) /Users/Shared 桥接文件：主 App（非沙盒）稳定写入。
        //    widget 沙盒需 temporary-exception 只读例外才能读。
        let bridge = URL(fileURLWithPath: "/Users/Shared/notification-island-snapshot.json")
        if let data = try? Data(contentsOf: bridge) {
            if let (d, s) = accept(data, "SHR") {
                age = s
                return (d, diag, age)
            }
        } else {
            diag.append("SHR:deny")
        }

        // 2) App Group 容器文件（沙盒双向合法通道）
        if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
            let u = container.appendingPathComponent("snapshot.json")
            if let data = try? Data(contentsOf: u) {
                if let (d, s) = accept(data, "GRP") {
                    age = s
                    return (d, diag, age)
                }
            } else {
                diag.append("GRP:empty")
            }
        } else {
            diag.append("GRP:nil")
        }

        // 3) App Group UserDefaults
        if let ud = UserDefaults(suiteName: groupID), let data = ud.data(forKey: "widgetSnapshot") {
            if let (d, s) = accept(data, "UD") {
                age = s
                return (d, diag, age)
            }
        } else {
            diag.append("UD:nil")
        }

        return (nil, diag, nil)
    }

    func placeholder(in context: Context) -> UnreadEntry {
        UnreadEntry(date: Date(), snapshot: nil, diag: ["placeholder"], ageSeconds: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (UnreadEntry) -> Void) {
        let (s, d, a) = probe()
        completion(UnreadEntry(date: Date(), snapshot: s, diag: d, ageSeconds: a))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UnreadEntry>) -> Void) {
        let (s, d, a) = probe()
        let entry = UnreadEntry(date: Date(), snapshot: s, diag: d, ageSeconds: a)
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(300))))
    }
}

struct NotificationIslandWidgetView: View {
    let entry: UnreadEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "bell.badge.fill").foregroundStyle(.green)
                Text("通知").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
            }
            if let s = entry.snapshot {
                HStack(spacing: 10) {
                    metric(icon: "message.fill", label: "微信", value: s.wechat)
                    metric(icon: "sparkles", label: "AI", value: s.aiSession)
                    metric(icon: "bell.fill", label: "钉钉", value: s.dingtalk)
                }
                let pending = s.aiPending ?? 0
                let active = s.aiActive ?? 0
                if pending > 0 || active > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: pending > 0 ? "exclamationmark.bubble.fill" : "sparkles")
                            .foregroundStyle(pending > 0 ? .orange : .green)
                        Text(pending > 0 ? "\(pending) 个待审批" : "\(active) 个会话运行中")
                            .font(.caption2)
                            .foregroundStyle(pending > 0 ? .orange : .secondary)
                    }
                }
            } else {
                Text("读不到数据").font(.caption).foregroundStyle(.red)
            }
            // 诊断信息直接展示，方便定位通道问题
            Text(diagLine)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.orange)
                .lineLimit(2)
        }
        .padding(10)
        .widgetURL(URL(string: "notificationisland://refresh"))
    }

    private var diagLine: String {
        var parts = entry.diag
        if let a = entry.ageSeconds { parts.append("age:\(a)s") }
        return parts.joined(separator: " ")
    }

    @ViewBuilder
    private func metric(icon: String, label: String, value: Int) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.caption).foregroundStyle(.secondary)
            Text(String(value))
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct NotificationIslandWidget: Widget {
    // 暂时沿用具名 V2：桌面已放置的实例绑定在 V2 上，改 kind 会让它变成
    // 「无法载入」。调试期间保持 V2 便于直接观察，收尾时再定最终值。
    let kind = "NotificationIslandWidgetV2"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NotificationIslandProvider()) { entry in
            NotificationIslandWidgetView(entry: entry)
        }
        .configurationDisplayName("Notch")
        .description("微信、AI 会话、钉钉的未读概览")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct NotificationIslandWidgetBundle: WidgetBundle {
    var body: some Widget { NotificationIslandWidget() }
}
