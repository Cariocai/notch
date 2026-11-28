import SwiftUI

struct NotchBarView: View {
    @ObservedObject var store: NotificationStore
    @ObservedObject var aiSessions: AISessionStore
    @ObservedObject var prefs: PreferencesStore
    @State private var flash = false

    private var dnd: Bool { prefs.isInDND }
    private var total: Int {
        NotificationSource.allCases.reduce(0) { $0 + (store.snapshot[$1] ?? 0) }
    }

    var body: some View {
        HStack(spacing: 0) {
            item(.wechat, icon: "message.fill", color: Color(red: 0.13, green: 0.77, blue: 0.36), label: "微信")
            aiItem
            item(.dingtalk, icon: "bell.fill", color: Color(red: 0.15, green: 0.58, blue: 0.98), label: "钉钉")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(white: 0.24), Color(white: 0.17)],
                    startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.6)
        )
        .shadow(color: flash ? Color.white.opacity(0.7) : .black.opacity(0.4), radius: flash ? 8 : 3, y: 1)
        .frame(height: 24)
        .contentShape(Rectangle())
        .onTapGesture { }
        .onReceive(store.objectWillChange) { _ in
            guard prefs.notifyFlash, !dnd else { return }
            let new = total
            if new > lastTotal {
                flash = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { flash = false }
            }
            lastTotal = new
        }
    }

    @State private var lastTotal = 0

    private var aiItem: some View {
        let approvals = aiSessions.pendingApprovals.count + aiSessions.pendingQuestions.count
        let hooked = !aiSessions.sessions.isEmpty
        let n = hooked ? aiSessions.activeCount : store.snapshot[.aiSession]
        let color = approvals > 0 ? Color.orange : Color(red: 0.66, green: 0.45, blue: 0.98)
        let active = approvals > 0 || (n ?? 0) > 0
        return HStack(spacing: 3) {
            Image(systemName: approvals > 0 ? "exclamationmark.bubble.fill" : "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? color : color.opacity(0.45))
                .frame(width: 13)
            Text(dnd ? "·" : (n.map { String($0) } ?? "-"))
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(active && !dnd ? .white : .white.opacity(n == nil ? 0.3 : 0.55))
        }
        .padding(.horizontal, 5)
        .help(approvals > 0 ? "\(approvals) 个 AI 审批待处理" : "AI 会话")
    }

    private func item(_ source: NotificationSource, icon: String, color: Color, label: String) -> some View {
        let n = store.snapshot[source]
        let active = (n ?? 0) > 0
        return HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? color : color.opacity(0.45))
                .frame(width: 13)
            Text(dnd ? "·" : numberText(n, source: source))
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(active && !dnd ? .white : .white.opacity(n == nil ? 0.3 : 0.55))
        }
        .padding(.horizontal, 5)
        .help(label)
    }

    private func numberText(_ n: Int?, source: NotificationSource) -> String {
        guard let n else { return "-" }
        return store.snapshot.isOverflow(source) ? "\(n)+" : "\(n)"
    }
}

struct NotificationGroup: Identifiable {
    let bundleID: String
    let items: [NotificationItem]
    var id: String { bundleID }
}

struct NotificationsPanelView: View {
    @ObservedObject var store: NotificationStore
    @ObservedObject var panelState: NotificationPanelState
    @ObservedObject var aiSessions: AISessionStore
    @State private var refreshTick = 0

    private var groups: [NotificationGroup] {
        let all = panelState.items
        let q = panelState.searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = q.isEmpty ? all : all.filter { item in
            item.displayTitle.lowercased().contains(q)
                || item.body.lowercased().contains(q)
                || AppInfo.displayName(for: item.bundleID).lowercased().contains(q)
        }
        let ids = Array(Set(filtered.map(\.bundleID))).sorted { a, b in
            let ca = filtered.first { $0.bundleID == a }?.deliveredAt ?? .distantPast
            let cb = filtered.first { $0.bundleID == b }?.deliveredAt ?? .distantPast
            return ca > cb
        }
        return ids.map { id in
            NotificationGroup(bundleID: id, items: filtered.filter { $0.bundleID == id })
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                AISessionsView(sessions: aiSessions)
                    .id(refreshTick)   // 收到 store 变化时强制重建，确保实时刷新

                Divider()
                    .background(Color.white.opacity(0.08))

                HStack(spacing: 6) {
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.blue)
                    Text("通知")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if !panelState.items.isEmpty {
                        Text("\(panelState.items.count)")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Color.white.opacity(0.08))
                            .clipShape(Capsule())
                    }
                }

                HStack(spacing: 6) {
                    TextField("搜索通知", text: $panelState.searchText)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button("全部已读") {
                        NotificationReader.markRead(panelState.items.map { $0.uuid })
                        panelState.clearAll()
                    }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(panelState.items.isEmpty)
                }

                if panelState.items.isEmpty {
                    let dbReadable = NotificationReader.isDBReadable
                    VStack(spacing: 6) {
                        if !panelState.loaded {
                            Text("读取中…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if !dbReadable {
                            Text("读不到通知，需授权完全磁盘访问")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("打开系统设置授权") {
                                if let url = URL(string: NotificationReader.fullDiskAccessURL) {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else {
                            Text("没有未读通知")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 80)
                } else {
                    LazyVStack(spacing: 6) {
                        ForEach(groups) { group in
                            groupRow(group)
                        }
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 340)
        .onReceive(aiSessions.objectWillChange) { _ in
            refreshTick += 1
        }
    }

    private func groupRow(_ group: NotificationGroup) -> some View {
        let isExpanded = panelState.expanded.contains(group.bundleID)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                // 左侧主体：点击展开/收起
                Button {
                    panelState.toggle(group.bundleID)
                } label: {
                    HStack(spacing: 10) {
                        appIcon(for: group.bundleID)
                            .frame(width: 30, height: 30)
                            .cornerRadius(7)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(AppInfo.displayName(for: group.bundleID))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(subtitle(for: group))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // 右侧：跳转 app 按钮
                Button {
                    AppInfo.openApp(group.bundleID)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 14))
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
                .help("打开 \(AppInfo.displayName(for: group.bundleID))")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            if isExpanded {
                Divider().padding(.horizontal, 10)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(group.items) { item in
                        notificationRow(item)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(white: 0.13))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.7)
        )
    }

    private func notificationRow(_ item: NotificationItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !item.displayTitle.isEmpty {
                Text(item.displayTitle)
                    .font(.system(size: 12, weight: .semibold))
            }
            if !item.body.isEmpty {
                Text(item.body)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            HStack {
                Text(timeText(item.deliveredAt))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("打开应用") {
                    NotificationOpener.openInBackground(item)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.17))
        .cornerRadius(8)
    }

    private func subtitle(for group: NotificationGroup) -> String {
        let latest = group.items.first?.deliveredAt ?? .distantPast
        return "\(group.items.count) 条未读 · \(timeText(latest))"
    }

    @ViewBuilder
    private func appIcon(for bundleID: String) -> some View {
        if let image = AppInfo.icon(for: bundleID) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "app.fill")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
        }
    }

    private func timeText(_ date: Date) -> String {
        let delta = Date().timeIntervalSince(date)
        if delta < 60 { return "刚刚" }
        if delta < 3600 { return "\(Int(delta / 60))分钟前" }
        if delta < 86400 { return "\(Int(delta / 3600))小时前" }
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm"
        return f.string(from: date)
    }
}
