import AppKit
import SwiftUI

extension Notification.Name {
    static let notchOpenSettings = Notification.Name("notchOpenSettings")
}

/// Vibe Island 风格面板：单个会话横向宽卡片，垂直堆叠（并排显示）。
struct VibePanelView: View {
    @ObservedObject var store: NotificationStore
    @ObservedObject var panelState: NotificationPanelState
    @ObservedObject var aiSessions: AISessionStore
    @ObservedObject var usageStore: UsageStore
    @State private var refreshTick = 0
    @State private var customAnswers: [String: String] = [:]
    @State private var questionSelections: [String: Set<String>] = [:]

    private var sessions: [AISession] {
        panelState.showArchived ? aiSessions.archivedSessions : aiSessions.sessions
    }

    /// 通知按 App 分组，支持搜索（与经典面板一致）。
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
        let _ = refreshTick
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(red: 0.13, green: 0.14, blue: 0.17, opacity: 0.95))
            VStack(alignment: .leading, spacing: 10) {
                // 顶部标题栏
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").foregroundStyle(.purple)
                    Text("AI 会话").font(.subheadline.weight(.semibold))
                    Spacer()
                    if !sessions.isEmpty {
                        Text("\(sessions.count)")
                            .font(.caption2).foregroundStyle(.secondary)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.white.opacity(0.08)).clipShape(Capsule())
                    }
                    // 归档切换：显示已归档 / 返回活跃
                    Button {
                        withAnimation { panelState.showArchived.toggle() }
                    } label: {
                        Image(systemName: panelState.showArchived ? "arrow.uturn.backward" : "archivebox")
                            .font(.caption).foregroundStyle(panelState.showArchived ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(panelState.showArchived ? "返回活跃会话" : "显示已归档会话")
                    // 用量切换
                    Button {
                        withAnimation { panelState.showUsage.toggle() }
                    } label: {
                        Image(systemName: "chart.bar.fill")
                            .font(.caption).foregroundStyle(panelState.showUsage ? .green : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("用量统计")
                    // 喇叭 + 设置齿轮（对应 Vibe 顶部装饰，点击打开设置）
                    Image(systemName: "speaker.wave.2.fill").font(.caption).foregroundStyle(.secondary)
                    Button {
                        NotificationCenter.default.post(name: .notchOpenSettings, object: nil)
                    } label: {
                        Image(systemName: "gearshape").font(.caption).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                ScrollView {
                    LazyVStack(spacing: 8) {
                        if panelState.showUsage {
                            usageView
                        } else {
                            ForEach(sessions) { s in
                                sessionCard(s)
                            }
                            if sessions.isEmpty {
                                VStack(spacing: 6) {
                                    Image(systemName: "bolt.horizontal.circle").font(.title2).foregroundStyle(.tertiary)
                                    Text("暂无会话").font(.caption).foregroundStyle(.tertiary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 100)
                            }
                        }

                        Divider().background(Color.white.opacity(0.08))

                        // 通知折叠
                        Button {
                            withAnimation { panelState.showNotificationsExpanded.toggle() }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "bell.badge.fill").foregroundStyle(.blue)
                                Text("通知").font(.caption.weight(.semibold))
                                if !panelState.items.isEmpty {
                                    Text("\(panelState.items.count)")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: panelState.showNotificationsExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                        if panelState.showNotificationsExpanded {
                            notificationsSection
                        }
                    }
                }
            }
            .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.10), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
        .onReceive(aiSessions.objectWillChange) { _ in refreshTick += 1 }
    }

    /// 单个会话横向宽卡片（Vibe 并排样式）：默认紧凑，点击展开详情。
    private func sessionCard(_ s: AISession) -> some View {
        let st = effectiveStatus(s)
        let approvals = aiSessions.pendingApprovals.filter { $0.sessionID == s.id }
        let questions = aiSessions.pendingQuestions.filter { $0.sessionID == s.id }
        let userLine = s.lastUserMessage.map { "你：\($0)" }
            ?? (s.lastAction.isEmpty ? "" : "你：\(s.lastAction)")
        let tools = Self.parseTools(s.toolsJSON)
        let isExpanded = panelState.expandedSessionID == s.id
        let preview = s.lastUserMessage ?? s.lastReply ?? s.lastAction
        return VStack(alignment: .leading, spacing: 8) {
            // 标题行：图标 + 标题 + 模型 chip + 终端图标 + 状态 + 展开箭头 + 归档
            HStack(spacing: 8) {
                agentIcon(s.tool).frame(width: 24, height: 24)
                Text(s.title?.isEmpty == false ? s.title! : "\(s.project) · \(s.tool.uppercased())")
                    .font(.headline).lineLimit(1)
                Spacer(minLength: 4)
                if let model = s.model, !model.isEmpty {
                    Text(model + (s.reasoningEffort.map { " · \($0)" } ?? ""))
                        .font(.caption2).padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.white.opacity(0.09)).cornerRadius(6)
                }
                if let bid = terminalBundleID(s), let icon = AppInfo.icon(for: bid) {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 15, height: 15).cornerRadius(3)
                }
                // 状态：进行中=动效，需要注意=橙点，其余=绿灯
                if st.isActive {
                    activityIndicator(color: .green, size: 10)
                } else if s.needsAttention {
                    Circle().fill(Color.orange).frame(width: 8, height: 8)
                } else {
                    Circle().fill(Color.green).frame(width: 8, height: 8)
                }
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
                Button {
                    if panelState.showArchived { aiSessions.unarchive(s.id) }
                    else { aiSessions.archive(s.id) }
                } label: {
                    Image(systemName: panelState.showArchived ? "arrow.uturn.backward" : "archivebox")
                        .font(.system(size: 11)).foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(panelState.showArchived ? "恢复此会话" : "归档此会话")
            }
            // 折叠时只显示一行预览；展开时显示完整详情
            if isExpanded {
                if !userLine.isEmpty {
                    Text(userLine).font(.body).foregroundStyle(.primary.opacity(0.9)).lineLimit(3)
                }
                if let reply = s.lastReply, !reply.isEmpty {
                    Text(reply).font(.body).foregroundStyle(.primary.opacity(0.85)).lineLimit(4)
                }
                if let stats = Self.formatStats(s.stats) {
                    Text(stats).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                }
                // 需要注意提示
                if s.needsAttention {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.caption2).foregroundStyle(.orange)
                        Text("需要注意").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                    }
                }
                // 子 Agent 列表
                if let saInfo = Self.parseNamedStatus(s.subagentInfo), !saInfo.isEmpty {
                    let running = saInfo.filter { $0.1 == "running" }.count
                    let done = saInfo.filter { $0.1 == "done" }.count
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Image(systemName: "network").font(.caption2).foregroundStyle(.purple)
                            Text("子 Agent · \(running) 运行中 / \(done) 完成")
                                .font(.caption2.weight(.medium)).foregroundStyle(.purple)
                        }
                        ForEach(saInfo, id: \.0) { name, status in
                            HStack(spacing: 5) {
                                Circle().fill(status == "running" ? Color.green : Color.gray).frame(width: 5, height: 5)
                                Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                                Text(status == "running" ? "运行中" : "完成").font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
                // 后台任务
                if let bgInfo = Self.parseNamedStatus(s.backgroundTasks), !bgInfo.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Image(systemName: "terminal").font(.caption2).foregroundStyle(.blue)
                            Text("后台任务 · \(bgInfo.count)")
                                .font(.caption2.weight(.medium)).foregroundStyle(.blue)
                        }
                        ForEach(bgInfo, id: \.0) { name, status in
                            HStack(spacing: 5) {
                                Circle().fill(status == "stopped" ? Color.gray : Color.blue).frame(width: 5, height: 5)
                                Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                            }
                        }
                    }
                }
                HStack(spacing: 8) {
                    if !tools.isEmpty {
                        FlowLayout(spacing: 5) {
                            ForEach(tools, id: \.self) { t in
                                Text(t).font(.caption2).foregroundStyle(.secondary)
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Color.white.opacity(0.07)).clipShape(Capsule())
                            }
                        }
                    }
                    Spacer()
                    jumpButton(s)
                }
            } else {
                // 折叠时：状态标签 + 活动 + 一行预览
                HStack(spacing: 6) {
                    Text(st.label).font(.caption2.weight(.medium))
                        .foregroundStyle(st.isActive ? .green : (s.needsAttention ? .orange : .secondary))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background((st.isActive ? Color.green : (s.needsAttention ? Color.orange : Color.white)).opacity(0.10))
                        .clipShape(Capsule())
                    if let activity = s.activity, !activity.isEmpty {
                        Text(activity).font(.caption2).foregroundStyle(.secondary)
                    }
                    if !preview.isEmpty {
                        Text(preview).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            // 审批卡片 + 提问卡片：折叠时也显示，避免漏掉等待中的交互
            ForEach(approvals) { approval in
                approvalCard(approval)
            }
            ForEach(questions) { q in
                questionCard(q)
            }
        }
        .padding(12)
        .background(Color.white.opacity(isExpanded ? 0.06 : 0.04))
        .cornerRadius(10)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.15)) {
                panelState.expandedSessionID = isExpanded ? nil : s.id
            }
        }
    }

    /// 用量视图：聚合 Claude jsonl + DSH stats。
    private var usageView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "chart.bar.fill").foregroundStyle(.green)
                Text("用量统计").font(.headline)
                Spacer()
                if let at = usageStore.refreshedAt {
                    Text(Self.agoText(at)).font(.caption2).foregroundStyle(.tertiary)
                }
            }
            // 总览
            HStack(spacing: 8) {
                usageTile(title: "总 Token", value: Self.compact(usageStore.totalTokens), color: .green)
                usageTile(title: "Claude 会话", value: "\(usageStore.claudeSessions)", color: .blue)
                usageTile(title: "DSH Token", value: Self.compact(usageStore.dshTokens), color: .purple)
            }
            // 按模型分组
            if usageStore.models.isEmpty {
                Text("暂无用量数据").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("按模型").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(usageStore.models) { m in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(m.id).font(.caption2).lineLimit(1)
                                Spacer()
                                Text(Self.compact(m.totalTokens)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            // 进度条（相对最大模型）
                            GeometryReader { geo in
                                let max = usageStore.models.first?.totalTokens ?? 1
                                let w = max > 0 ? CGFloat(m.totalTokens) / CGFloat(max) * geo.size.width : 0
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color.green.opacity(0.6))
                                    .frame(width: w, height: 3)
                            }
                            .frame(height: 3)
                            Text("输入 \(Self.compact(m.input)) · 输出 \(Self.compact(m.output)) · 缓存 \(Self.compact(m.cacheRead)) · \(m.messages) 条")
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.04))
        .cornerRadius(10)
    }

    private func usageTile(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(color.opacity(0.08)).cornerRadius(8)
    }

    private func approvalCard(_ approval: PendingApproval) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange)
                Text("工具审批").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
            }
            Text(approval.description).font(.caption2).foregroundStyle(.primary)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Button { aiSessions.decide(approval.id, allow: false) } label: {
                    Text("拒绝").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.small)
                Button { aiSessions.decide(approval.id, allow: true) } label: {
                    Text("允许").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.small)
            }
            // 审批策略：手动 / 自动 / 跳过（对齐 Vibe ExitPlan）
            Picker("", selection: Binding(
                get: { aiSessions.approvalMode },
                set: { aiSessions.approvalMode = $0 }
            )) {
                Text("手动审批").tag(AISessionStore.ApprovalMode.manual)
                Text("自动模式").tag(AISessionStore.ApprovalMode.auto)
                Text("跳过权限").tag(AISessionStore.ApprovalMode.bypass)
            }
            .pickerStyle(.segmented).controlSize(.mini)
            .labelsHidden()
        }
        .padding(9)
        .background(Color.orange.opacity(0.10))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.35), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func questionCard(_ q: PendingQuestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Text("?").font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white).frame(width: 20, height: 20)
                    .background(Color.orange).clipShape(RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 1) {
                    if let header = q.header, !header.isEmpty {
                        Text(header).font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                    }
                    Text(q.question).font(.caption.weight(.medium)).foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let detail = q.detail, !detail.isEmpty {
                Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(q.options.enumerated()), id: \.offset) { idx, opt in
                let selected = questionSelections[q.id]?.contains(opt.label) ?? false
                Button {
                    if q.multiSelect {
                        // 多选：切换选中，不立即提交。
                        var set = questionSelections[q.id] ?? []
                        if set.contains(opt.label) { set.remove(opt.label) } else { set.insert(opt.label) }
                        questionSelections[q.id] = set
                    } else {
                        aiSessions.answer(q.id, selected: [opt.label])
                    }
                } label: {
                    HStack(spacing: 8) {
                        if q.multiSelect {
                            Image(systemName: selected ? "checkmark.square.fill" : "square")
                                .font(.system(size: 12)).foregroundStyle(selected ? .orange : .secondary)
                        } else {
                            Text("\(idx + 1)").font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.9)).frame(width: 18, height: 18)
                                .background(Color.white.opacity(0.16)).clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        Text(opt.label).font(.caption2)
                        Spacer()
                        if let d = opt.detail, !d.isEmpty {
                            Text(d).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(selected ? Color.orange.opacity(0.16) : Color.white.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 5) {
                TextField(q.multiSelect ? "补充回答（可选）…" : "输入或粘贴回答…", text: Binding(
                    get: { customAnswers[q.id] ?? "" },
                    set: { customAnswers[q.id] = $0 }
                ))
                .textFieldStyle(.roundedBorder).font(.caption2)
                Button {
                    let picked = Array(questionSelections[q.id] ?? [])
                    let custom = customAnswers[q.id]
                    // 多选：selected 可带多个，custom 作为补充；单选：custom 覆盖（selected 留空）。
                    if q.multiSelect {
                        aiSessions.answer(q.id, selected: picked, custom: custom)
                    } else {
                        aiSessions.answer(q.id, selected: [], custom: custom)
                    }
                } label: {
                    Image(systemName: "paperplane.fill").font(.system(size: 11))
                }
                .buttonStyle(.borderedProminent).controlSize(.small)
                .disabled(q.multiSelect
                    ? (questionSelections[q.id]?.isEmpty ?? true) && (customAnswers[q.id] ?? "").isEmpty
                    : (customAnswers[q.id] ?? "").isEmpty)
            }
            if q.multiSelect {
                let count = questionSelections[q.id]?.count ?? 0
                if count > 0 {
                    Text("已选 \(count) 项").font(.caption2).foregroundStyle(.orange)
                }
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.08))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.orange.opacity(0.3), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private func jumpButton(_ s: AISession) -> some View {
        Button {
            if s.tool == "dsh" { AppInfo.openApp("com.deepseek.dsh") }
            else if let bid = terminalBundleID(s) { AppInfo.openApp(bid) }
        } label: {
            Label(s.tool == "dsh" ? "打开 DSH" : "打开 \(terminalLabel(s))",
                  systemImage: "rectangle.on.rectangle.angled")
                .font(.caption)
        }
        .buttonStyle(.bordered).controlSize(.small)
    }

    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 搜索 + 全部已读
            HStack(spacing: 6) {
                TextField("搜索通知", text: $panelState.searchText)
                    .textFieldStyle(.roundedBorder).font(.caption)
                Button("全部已读") {
                    NotificationReader.markRead(panelState.items.map { $0.uuid })
                    panelState.clearAll()
                }
                .buttonStyle(.bordered).controlSize(.small)
                .disabled(panelState.items.isEmpty)
            }
            if panelState.items.isEmpty {
                let dbReadable = NotificationReader.isDBReadable
                VStack(spacing: 6) {
                    if !panelState.loaded {
                        Text("读取中…").font(.caption).foregroundStyle(.secondary)
                    } else if !dbReadable {
                        Text("读不到通知，需授权完全磁盘访问").font(.caption).foregroundStyle(.secondary)
                        Button("打开系统设置授权") {
                            if let url = URL(string: NotificationReader.fullDiskAccessURL) {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    } else {
                        Text("没有未读通知").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(groups) { group in
                            notificationGroupRow(group)
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
    }

    /// 通知分组行（点击标题展开/收起，与经典面板一致）。
    private func notificationGroupRow(_ group: NotificationGroup) -> some View {
        let expanded = panelState.expanded.contains(group.bundleID)
        let unread = group.items.count
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let icon = AppInfo.icon(for: group.bundleID) {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 16, height: 16).cornerRadius(4)
                }
                Text(AppInfo.displayName(for: group.bundleID)).font(.caption2.weight(.semibold))
                Text("\(unread)").font(.caption2).foregroundStyle(.secondary)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Color.white.opacity(0.08)).clipShape(Capsule())
                Spacer()
                // 跳转 App
                Button {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: group.bundleID) {
                        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                    }
                } label: {
                    Image(systemName: "arrow.forward").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).help("打开该 App")
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .onTapGesture { panelState.toggle(group.bundleID) }
            if expanded {
                ForEach(group.items) { item in
                    HStack(spacing: 6) {
                        Text(item.displayTitle).font(.caption2).lineLimit(1)
                        Spacer()
                        Text(Self.agoText(item.deliveredAt)).font(.caption2).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { NotificationOpener.openInBackground(item) }
                }
                .padding(.leading, 22)
            }
        }
        .padding(8)
        .background(Color.white.opacity(0.04)).cornerRadius(8)
    }

    // MARK: helpers
    /// 进行中的动效：持续旋转的小圆环（TimelineView 驱动，视图重建不打断）。
    private func activityIndicator(color: Color, size: CGFloat) -> some View {
        TimelineView(.animation) { timeline in
            let angle = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360
            Image(systemName: "circle.dashed")
                .font(.system(size: size, weight: .semibold))
                .rotationEffect(.degrees(angle))
                .foregroundStyle(color)
        }
    }

    private func agentIcon(_ tool: String) -> some View {
        let name: String = tool == "dsh" ? "dsh-agent-icon" : "\(tool)-agent-icon"
        return Group {
            if let img = NSImage(named: NSImage.Name(name)) {
                Image(nsImage: img).resizable().scaledToFit()
            } else {
                Image(systemName: tool == "dsh" ? "fish.fill" : "sparkles").foregroundStyle(.secondary)
            }
        }
    }
    private func terminalBundleID(_ s: AISession) -> String? {
        if s.tool == "dsh" { return "com.deepseek.dsh" }
        guard let a = s.terminalApp?.lowercased() else { return nil }
        switch a {
        case "otty": return "io.appmakes.otty"
        case "apple_terminal","terminal": return "com.apple.Terminal"
        case "iterm","iterm.app","iterm2": return "com.googlecode.iterm2"
        case "ghostty": return "com.mitchellh.ghostty"
        case "wezterm": return "com.github.wez.wezterm"
        case "vscode": return "com.microsoft.VSCode"
        default: return nil
        }
    }
    private func terminalLabel(_ s: AISession) -> String {
        if s.tool == "dsh" { return "DSH App" }
        return s.terminalApp.map { $0.lowercased() == "otty" ? "Otty" : $0 } ?? "终端"
    }
    private func effectiveStatus(_ s: AISession) -> AISession.Status { aiSessions.effectiveStatus(s) }
    private static func compact(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fK", Double(n) / 1_000) }
        return "\(n)"
    }

    private static func agoText(_ date: Date) -> String {
        let d = Date().timeIntervalSince(date)
        if d < 60 { return "刚刚" }
        if d < 3600 { return "\(Int(d / 60))分钟前" }
        if d < 86400 { return "\(Int(d / 3600))小时前" }
        return "\(Int(d / 86400))天前"
    }

    private static func formatStats(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, let d = raw.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        let f: (String) -> String = { k in
            if let v = o[k] as? Int { return "\(v)" }
            if let v = o[k] as? Double { return String(format: "%.0f", v) }
            return "0"
        }
        return "\(f("turns")) 轮 · \(f("steps")) 步 · \(f("llmMs"))ms"
    }
    private static func parseNamedStatus(_ raw: String?) -> [(String, String)]? {
        guard let raw, let d = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return nil }
        return arr.compactMap { item in
            guard let name = item["name"] as? String else { return nil }
            let status = (item["status"] as? String) ?? "running"
            return (name, status)
        }
    }

    private static func parseTools(_ raw: String?) -> [String] {
        guard let raw, let d = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: d) as? [String] else { return [] }
        return Array(arr.prefix(6))
    }
}
