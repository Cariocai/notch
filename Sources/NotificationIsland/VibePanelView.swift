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
    @State private var refreshTick = 0
    @State private var showNotifications = false

    private var sessions: [AISession] { aiSessions.sessions }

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

                        Divider().background(Color.white.opacity(0.08))

                        // 通知折叠
                        Button {
                            withAnimation { showNotifications.toggle() }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "bell.badge.fill").foregroundStyle(.blue)
                                Text("通知").font(.caption.weight(.semibold))
                                if !panelState.items.isEmpty {
                                    Text("\(panelState.items.count)")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: showNotifications ? "chevron.up" : "chevron.down")
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                        if showNotifications {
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

    /// 单个会话横向宽卡片（Vibe 并排样式）。
    private func sessionCard(_ s: AISession) -> some View {
        let st = effectiveStatus(s)
        let userLine = s.lastUserMessage.map { "你：\($0)" }
            ?? (s.lastAction.isEmpty ? "" : "你：\(s.lastAction)")
        let tools = Self.parseTools(s.toolsJSON)
        return VStack(alignment: .leading, spacing: 8) {
            // 标题行：图标 + 标题 + 模型 chip + 终端图标 + 状态 + 时间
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
                if st == .running {
                    activityIndicator(color: .green, size: 10)
                } else {
                    Circle().fill(Color.green).frame(width: 8, height: 8)
                }
            }
            // 用户消息 / AI 回复
            if !userLine.isEmpty {
                Text(userLine).font(.body).foregroundStyle(.primary.opacity(0.9)).lineLimit(3)
            }
            if let reply = s.lastReply, !reply.isEmpty {
                Text(reply).font(.body).foregroundStyle(.primary.opacity(0.85)).lineLimit(4)
            }
            if let stats = Self.formatStats(s.stats) {
                Text(stats).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
            }
            // 工具标签 + 跳转按钮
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
        }
        .padding(12)
        .background(Color.white.opacity(0.04))
        .cornerRadius(10)
        .contentShape(Rectangle())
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
        ScrollView {
            LazyVStack(spacing: 5) {
                ForEach(panelState.items.prefix(40)) { item in
                    HStack(spacing: 7) {
                        if let icon = AppInfo.icon(for: item.bundleID) {
                            Image(nsImage: icon).resizable().scaledToFit().frame(width: 16, height: 16).cornerRadius(4)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.displayTitle).font(.caption2).lineLimit(1)
                            Text(item.body).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { NotificationOpener.openInBackground(item) }
                }
            }
        }
        .frame(maxHeight: 200)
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
    private func effectiveStatus(_ s: AISession) -> AISession.Status { s.status }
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
    private static func parseTools(_ raw: String?) -> [String] {
        guard let raw, let d = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: d) as? [String] else { return [] }
        return Array(arr.prefix(6))
    }
}
