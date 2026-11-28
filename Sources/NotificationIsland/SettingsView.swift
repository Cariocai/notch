import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AISettingsStore
    @ObservedObject var prefs: PreferencesStore
    var onToggle: () -> Void
    var onInstallHooks: () -> Void
    var onShowChangelog: () -> Void
    var onCheckUpdate: () -> Void
    // 用计算属性，每次渲染都重新检测，彻底绕开 @State 初始化时机问题。
    @State private var refreshTick = 0
    private var diagnostics: [DiagnosticItem] {
        let _ = refreshTick  // 让「重新检测」按钮能触发重算
        return Diagnostics.checkAll()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                statusSection
                aiSection
                panelSection
                notifySection
                dndSection
                aboutSection
            }
            .padding(20)
        }
        .frame(width: 420, height: 540)
        .background(Color(NSColor.windowBackgroundColor))
            }

    private var statusSection: some View {
        SettingGroup(title: "运行状态", icon: "heartbeat", color: .teal) {
            ForEach(diagnostics) { item in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: item.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(item.ok ? .green : .orange)
                        .font(.system(size: 14))
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(item.title)
                                .font(.caption.weight(.semibold))
                            if let url = item.settingsURL, !item.ok {
                                Button(item.id == "fda" ? "怎么授权" : "去设置") {
                                    if item.id == "fda" {
                                        showFDAGuide()
                                    } else {
                                        NSWorkspace.shared.open(URL(string: url)!)
                                    }
                                }
                                .font(.caption2)
                                .buttonStyle(.plain)
                                .foregroundStyle(.blue)
                            }
                        }
                        Text(item.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            Button("重新检测") { refreshTick += 1 }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40)
                .cornerRadius(9)
            VStack(alignment: .leading, spacing: 2) {
                Text("Notch").font(.system(size: 20, weight: .bold))
                Text("通知与 AI 会话概览").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func showFDAGuide() {
        let alert = NSAlert()
        alert.messageText = "授权完全磁盘访问（3 步）"
        alert.informativeText = """
        通知内容存在系统保护目录里，需要授权 Notch 才能读取。最简单的方式是把 App 拖进列表：

        1. 点「打开设置」→ 系统设置会跳到「隐私与安全性 → 完全磁盘访问」
        2. 点「同时显示 App」→ 会打开 Finder 并选中 Notch.app
        3. 把选中的 Notch.app 拖进完全磁盘访问列表，确保开关打开
        4. 退出并重新打开 Notch（授权对已运行的进程不生效）

        回到本窗口点「重新检测」，变绿即生效。
        """
        alert.addButton(withTitle: "打开设置并显示 App")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            if let url = URL(string: NotificationReader.fullDiskAccessURL) {
                NSWorkspace.shared.open(url)
            }
            // 在 Finder 里选中 Notch.app，方便直接拖进授权列表。
            let appPath = Bundle.main.bundleURL
            NSWorkspace.shared.activateFileViewerSelecting([appPath])
        }
    }

    private var aiSection: some View {
        SettingGroup(title: "AI 会话", icon: "sparkles", color: .purple) {
            Text("安装 hook 后，Claude / Codex / Qoder / WorkBuddy / CodeBuddy 的会话状态会实时显示在面板里，可审批、跳回终端。与已有 hook 共存，不覆盖。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("安装 / 更新 Hook") { onInstallHooks() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

            Divider().padding(.vertical, 4)
            Text("参与轮询统计的工具").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Config.aiTools, id: \.name) { tool in
                Toggle(tool.displayName, isOn: Binding(
                    get: { settings.isEnabled(tool.name) },
                    set: { enabled in
                        settings.setEnabled(tool.name, enabled)
                        onToggle()
                    }
                ))
                .font(.caption)
            }
        }
    }

    private var panelSection: some View {
        SettingGroup(title: "面板样式", icon: "rectangle.topthird.inset.filled", color: .purple) {
            Picker("样式", selection: $prefs.useNotchPanel) {
                Text("伪刘海屏").tag(true)
                Text("经典弹窗").tag(false)
            }
            .pickerStyle(.segmented)
            Text("伪刘海屏：点击胶囊后从屏幕顶部中央展开；经典弹窗：从菜单栏下方弹出。下次点击生效。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var notifySection: some View {
        SettingGroup(title: "通知", icon: "bell.badge.fill", color: .green) {
            Toggle("新通知胶囊高亮", isOn: $prefs.notifyFlash)
                .font(.caption)
            Button("清除已读记录") { NotificationReader.clearRead() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private var dndSection: some View {
        SettingGroup(title: "免打扰", icon: "moon.fill", color: .indigo) {
            Toggle("开启免打扰时段", isOn: $prefs.dndEnabled)
                .font(.caption)
            if prefs.dndEnabled {
                HStack(spacing: 8) {
                    Text("从").font(.caption2).foregroundStyle(.secondary)
                    TimePicker(minutes: $prefs.dndStart)
                    Text("到").font(.caption2).foregroundStyle(.secondary)
                    TimePicker(minutes: $prefs.dndEnd)
                }
                Text("免打扰时段内胶囊数字隐藏，AI 审批仍会高亮提醒。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var aboutSection: some View {
        SettingGroup(title: "关于", icon: "info.circle.fill", color: .blue) {
            HStack {
                Text("版本").font(.caption)
                Spacer()
                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button("更新日志") { onShowChangelog() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("检查更新") { onCheckUpdate() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            TextField("更新源 URL（可选）", text: Binding(
                get: { UpdateChecker.feedURL },
                set: { UpdateChecker.feedURL = $0 }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.caption2)
            Text("填 JSON 更新源地址后，「检查更新」才会生效。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Button("辅助功能权限…") {
                if let url = URL(string: Config.accessibilitySettingsURL) {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button("完全磁盘访问…") {
                if let url = URL(string: NotificationReader.fullDiskAccessURL) {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}

/// 系统设置风格的分组卡片。
struct SettingGroup<Content: View>: View {
    let title: String
    let icon: String
    let color: Color
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(color)
                    .cornerRadius(6)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
}

struct TimePicker: View {
    @Binding var minutes: Int
    var body: some View {
        Stepper(value: Binding(
            get: { minutes / 60 },
            set: { minutes = $0 * 60 + (minutes % 60) }
        ), in: 0...23) {
            Text(String(format: "%02d:%02d", minutes / 60, minutes % 60))
                .font(.caption.monospacedDigit())
        }
        .frame(width: 100)
    }
}
