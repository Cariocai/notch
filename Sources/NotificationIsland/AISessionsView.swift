import SwiftUI
import AppKit

struct AISessionsView: View {
    @ObservedObject var sessions: AISessionStore
    @State private var customAnswers: [String: String] = [:]
    @State private var questionSelections: [String: Set<String>] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.purple)
                Text("AI 会话").font(.subheadline.weight(.semibold))
                Spacer()
                if !sessions.sessions.isEmpty {
                    Text("\(sessions.activeCount) 活跃")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.green.opacity(0.14))
                        .clipShape(Capsule())
                }
            }

            if sessions.sessions.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.horizontal.circle")
                        .foregroundStyle(.tertiary)
                    Text("暂无 hook 会话（装了 hook 后自动出现）")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 4)
            } else {
                ForEach(sessions.sessions) { session in
                    sessionRow(session)
                }
            }
        }
    }

    private func sessionRow(_ session: AISession) -> some View {
        let approvals = sessions.pendingApprovals.filter { $0.sessionID == session.id }
        let questions = sessions.pendingQuestions.filter { $0.sessionID == session.id }
        let name = session.tool == "dsh" ? "DSH" : session.tool.uppercased()
        let mainTitle = session.title?.isEmpty == false ? session.title! : "\(session.project) · \(name)"
        return VStack(alignment: .leading, spacing: 8) {
            // 标题行：来源图标 + 会话标题 + 项目 + 状态 chip
            HStack(spacing: 7) {
                agentIcon(session.tool)
                    .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(mainTitle)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text(subtitleText(session))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                statusChip(effectiveStatus(session))
                Button {
                    sessions.archive(session.id)
                } label: {
                    Image(systemName: "archivebox")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("归档此会话（再次发言会自动恢复）")
            }

            // 模型标签 + 终端 app 图标（Vibe Island 风格）
            HStack(spacing: 5) {
                if let model = session.model, !model.isEmpty {
                    Image(systemName: "cpu")
                        .font(.system(size: 9))
                    Text(model)
                        .font(.caption2.monospacedDigit())
                    if let effort = session.reasoningEffort, !effort.isEmpty {
                        Text("· \(effort)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                // 终端 app 图标：用户一眼看出 agent 在哪个终端里跑。
                if let bid = terminalBundleID(session), let icon = AppInfo.icon(for: bid) {
                    Image(nsImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 13, height: 13)
                        .cornerRadius(3)
                        .help(terminalName(session))
                }
                Text(Self.agoText(session.updatedAt))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.secondary)

            // 用户消息 / 动作 / AI 回复摘要
            // DSH 有独立的用户消息字段，优先显示，不被工具动作覆盖。
            let userLine = session.lastUserMessage.map { "你：\($0)" }
                ?? (session.lastAction.hasPrefix("你：") || session.lastAction.isEmpty
                    ? session.lastAction : "你：\(session.lastAction)")
            Text(userLine.isEmpty ? "准备中…" : userLine)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let reply = session.lastReply, !reply.isEmpty {
                Text(reply)
                    .font(.caption2)
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let statsText = Self.formatStats(session.stats) {
                Text(statsText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            // 工具调用标签行（Vibe Island 风格）：轨迹数 / 编队数 + 最近工具名。
            if session.toolCount > 0 || !Self.parseTools(session.toolsJSON).isEmpty {
                let tools = Self.parseTools(session.toolsJSON)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        metaChip("轨迹 \(session.toolCount)", icon: "chart.line.uptrend.xyaxis", color: .blue)
                        if session.subagents > 0 {
                            metaChip("编队 \(session.subagents)", icon: "person.3", color: .purple)
                        }
                    }
                    if !tools.isEmpty {
                        FlowLayout(spacing: 4) {
                            ForEach(tools, id: \.self) { tool in
                                Text(tool)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.white.opacity(0.07))
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }

            // 审批卡片：橙色高亮
            ForEach(approvals) { approval in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Image(systemName: "hand.raised.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text("工具审批")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    Text(approval.description)
                        .font(.caption2)
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Button {
                            sessions.decide(approval.id, allow: false)
                        } label: {
                            Text("拒绝").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button {
                            sessions.decide(approval.id, allow: true)
                        } label: {
                            Text("允许").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(9)
                .background(Color.orange.opacity(0.10))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.35), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            // 提问卡片：数字序号 + 整行选项 + 输入框
            ForEach(questions) { q in
                questionCard(q)
            }

            // 底部跳转 chip：带上终端名以区分会话所在终端。
            HStack(spacing: 6) {
                Button {
                    TerminalJump.jump(session)
                } label: {
                    Label(jumpLabel(session), systemImage: session.tool == "dsh" ? "app.badge" : "terminal")
                        .font(.caption2)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Spacer()
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(white: 0.13))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.7)
        )
    }

    @ViewBuilder
    private func questionCard(_ q: PendingQuestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // 序号方块 + 标题
            HStack(spacing: 7) {
                Text("?")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Color.orange)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 1) {
                    if let header = q.header, !header.isEmpty {
                        Text(header)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    Text(q.question)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let detail = q.detail, !detail.isEmpty {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // 整行选项按钮（多选时切换选中，不立即提交）
            ForEach(Array(q.options.enumerated()), id: \.offset) { idx, opt in
                let selected = questionSelections[q.id]?.contains(opt.label) ?? false
                Button {
                    if q.multiSelect {
                        var set = questionSelections[q.id] ?? []
                        if set.contains(opt.label) { set.remove(opt.label) } else { set.insert(opt.label) }
                        questionSelections[q.id] = set
                    } else {
                        sessions.answer(q.id, selected: [opt.label])
                    }
                } label: {
                    HStack(spacing: 8) {
                        if q.multiSelect {
                            Image(systemName: selected ? "checkmark.square.fill" : "square")
                                .font(.system(size: 12))
                                .foregroundStyle(selected ? .orange : .secondary)
                        } else {
                            Text("\(idx + 1)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.9))
                                .frame(width: 18, height: 18)
                                .background(Color.white.opacity(0.16))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        Text(opt.label)
                            .font(.caption2)
                        Spacer()
                        if let d = opt.detail, !d.isEmpty {
                            Text(d)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(selected ? Color.orange.opacity(0.16) : Color.white.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
            // 自定义输入（多选时作为补充，单选时覆盖）
            HStack(spacing: 5) {
                TextField(q.multiSelect ? "补充回答（可选）…" : "输入或粘贴回答…", text: Binding(
                    get: { customAnswers[q.id] ?? "" },
                    set: { customAnswers[q.id] = $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.caption2)
                Button {
                    let picked = Array(questionSelections[q.id] ?? [])
                    let custom = customAnswers[q.id]
                    if q.multiSelect {
                        sessions.answer(q.id, selected: picked, custom: custom)
                    } else {
                        sessions.answer(q.id, selected: [], custom: custom)
                    }
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(q.multiSelect
                    ? (questionSelections[q.id]?.isEmpty ?? true) && (customAnswers[q.id] ?? "").isEmpty
                    : (customAnswers[q.id] ?? "").isEmpty)
            }
            if q.multiSelect, let count = questionSelections[q.id]?.count, count > 0 {
                Text("已选 \(count) 项").font(.caption2).foregroundStyle(.orange)
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.08))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.orange.opacity(0.3), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    @ViewBuilder
    private func agentIcon(_ tool: String) -> some View {
        let name = "\(tool)-agent-icon"
        if let path = Bundle.main.path(forResource: name, ofType: "png"),
           let img = NSImage(contentsOfFile: path) {
            Image(nsImage: img)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: tool == "dsh" ? "sparkles.rectangle.stack.fill" : "terminal.fill")
                .font(.system(size: 16))
                .foregroundStyle(tool == "dsh" ? .orange : .purple)
                .frame(width: 24, height: 24)
                .background(Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    @ViewBuilder
    private func statusChip(_ s: AISession.Status) -> some View {
        let color = statusColor(s)
        HStack(spacing: 4) {
            // 运行中显示旋转指示器，基于 TimelineView 驱动，视图重建不打断动画。
            if s == .running {
                TimelineView(.animation) { timeline in
                    let angle = (timeline.date.timeIntervalSinceReferenceDate).truncatingRemainder(dividingBy: 1.0) * 360
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(angle))
                        .foregroundStyle(color)
                }
            }
            Text(statusText(s))
                .font(.caption2.weight(.medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(color.opacity(0.16))
        .clipShape(Capsule())
    }

    /// 跳转按钮文案：DSH 显示「打开 DSH」，CLI 带上终端名以区分。
    private func jumpLabel(_ session: AISession) -> String {
        if session.tool == "dsh" { return "打开 DSH" }
        guard let app = session.terminalApp, !app.isEmpty else { return "跳回终端" }
        let friendly: [String: String] = [
            "Apple_Terminal": "Terminal", "iTerm.app": "iTerm2", "iTerm": "iTerm2",
            "vscode": "VS Code", "Ghostty": "Ghostty", "WezTerm": "WezTerm",
            "Alacritty": "Alacritty", "kitty": "kitty", "Otty": "Otty", "otty": "Otty"
        ]
        return "跳回 \(friendly[app] ?? app)"
    }

    private func metaChip(_ text: String, icon: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 9))
            Text(text).font(.caption2)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
    }

    private static func parseTools(_ raw: String?) -> [String] {
        guard let raw, let data = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [String] else { return [] }
        return arr
    }

    /// 相对时间："刚刚"/"2分钟前"/"1小时前"。
    private static func agoText(_ date: Date) -> String {
        let d = Date().timeIntervalSince(date)
        if d < 60 { return "刚刚" }
        if d < 3600 { return "\(Int(d / 60))分钟前" }
        if d < 86400 { return "\(Int(d / 3600))小时前" }
        return "\(Int(d / 86400))天前"
    }

    /// 把 DSH sessionStats 格式化成一行：轮次/步数 · 模型耗时 · token。
    private static func formatStats(_ raw: String?) -> String? {
        guard let raw, let data = raw.data(using: .utf8),
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let turns = d["turns"] as? Int ?? 0
        let steps = d["steps"] as? Int ?? 0
        let llmMs = d["llmMs"] as? Int ?? 0
        let tokens = d["decodeTokens"] as? Int ?? 0
        guard turns > 0 || steps > 0 || llmMs > 0 else { return nil }
        let secs = llmMs > 0 ? String(format: "%.1fs", Double(llmMs) / 1000) : nil
        var parts = ["\(turns) 轮", "\(steps) 步"]
        if let secs { parts.append(secs) }
        if tokens > 0 { parts.append("\(tokens) tok") }
        return parts.joined(separator: " · ")
    }

    private func statusColor(_ s: AISession.Status) -> Color {
        switch s {
        case .waitingApproval: return .orange
        case .running: return .green
        case .done: return .blue
        case .idle: return .gray
        }
    }

    /// 终端 app 的 bundle id，用于取图标（DSH / Otty / Terminal / iTerm…）。
    private func terminalBundleID(_ session: AISession) -> String? {
        if session.tool == "dsh" { return "com.deepseek.dsh" }
        guard let app = session.terminalApp?.lowercased(), !app.isEmpty else { return nil }
        switch app {
        case "otty": return "io.appmakes.otty"
        case "apple_terminal", "terminal": return "com.apple.Terminal"
        case "iterm", "iterm.app", "iterm2": return "com.googlecode.iterm2"
        case "ghostty": return "com.mitchellh.ghostty"
        case "wezterm": return "com.github.wez.wezterm"
        case "alacritty": return "org.alacritty"
        case "kitty": return "net.kovidgoyal.kitty"
        case "vscode": return "com.microsoft.VSCode"
        default: return nil
        }
    }

    /// 终端可读名（用于图标 tooltip）。
    private func terminalName(_ session: AISession) -> String {
        if session.tool == "dsh" { return "DSH App" }
        guard let app = session.terminalApp, !app.isEmpty else { return "终端" }
        let friendly: [String: String] = [
            "Otty": "Otty", "otty": "Otty", "Apple_Terminal": "Terminal",
            "iTerm.app": "iTerm2", "iTerm": "iTerm2", "vscode": "VS Code",
            "Ghostty": "Ghostty", "WezTerm": "WezTerm", "Alacritty": "Alacritty", "kitty": "kitty"
        ]
        return friendly[app] ?? app
    }

    /// 副标题：项目 · 终端（DSH 显示 DSH App，CLI 显示所在终端）。
    private func subtitleText(_ session: AISession) -> String {
        let terminal: String
        if session.tool == "dsh" {
            terminal = "DSH App"
        } else if let app = session.terminalApp, !app.isEmpty {
            let friendly: [String: String] = [
                "Apple_Terminal": "Terminal", "iTerm.app": "iTerm2", "iTerm": "iTerm2",
                "vscode": "VS Code", "Otty": "Otty", "otty": "Otty", "Ghostty": "Ghostty",
                "WezTerm": "WezTerm", "Alacritty": "Alacritty", "kitty": "kitty"
            ]
            terminal = friendly[app] ?? app
        } else {
            terminal = "终端"
        }
        return "\(session.project) · \(terminal)"
    }

    /// 运行中没有新事件超过 45 秒，视为已完成（避免空闲会话一直转）。
    private func effectiveStatus(_ session: AISession) -> AISession.Status { sessions.effectiveStatus(session) }

    private func statusText(_ s: AISession.Status) -> String {
        switch s {
        case .waitingApproval: return "待处理"
        case .running: return "运行中"
        case .done: return "已完成"
        case .idle: return "空闲"
        }
    }
}

/// 简单的流式布局：子视图按行排列，放不下自动换行。
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowH + spacing
                rowH = 0
            }
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowH + spacing
                rowH = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
    }
}
