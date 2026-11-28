import AppKit
import SwiftUI
import ApplicationServices
import Combine

@main
struct NotificationIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene { Settings { EmptyView() } }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let settings = AISettingsStore()
    private let prefs = PreferencesStore()
    private let launcher = AppLauncher()
    private var clickMonitor: Any?
    private var settingsWindow: NSWindow?
    private var changelogWindow: NSWindow?
    private var panelPopover: NSPopover?
    private lazy var notchPanel = NotchPanelController(store: store, panelState: panelState, aiSessions: aiSessions, usageStore: usageStore)
    private let panelState = NotificationPanelState()
    private let store = NotificationStore(adapters: [
        WeChatAdapter(),
        AIAdapter(),
        DingTalkAdapter()
    ])
    private let aiSessions = AISessionStore()
    private let usageStore = UsageStore()
    private let hookServer = HookServer.shared
    private let dbWatcher = NotificationDBWatcher()
    private var cancellables = Set<AnyCancellable>()

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "notificationisland" {
            // notificationisland://approve?id=<审批id>&allow=1|0 —— 外部/快捷指令答复审批。
            if url.host == "approve",
               let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                 .queryItems?.first(where: { $0.name == "id" })?.value {
                let allow = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "allow" })?.value == "1"
                aiSessions.decide(id, allow: allow)
            } else if url.host == "answer",
                      let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "id" })?.value {
                // notificationisland://answer?id=<问题id>&selected=a,b&custom=文本
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let selected = items.first(where: { $0.name == "selected" })?.value?
                    .split(separator: ",").map(String.init) ?? []
                let custom = items.first(where: { $0.name == "custom" })?.value
                aiSessions.answer(id, selected: selected, custom: custom)
            } else {
                Task { @MainActor in await store.refresh() }
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 自动安装 DSH 桥接插件到稳定目录并注册（对齐 Vibe Island 的无感安装）。
        DshPluginInstaller.installIfNeeded()
        showPermissionOnboardingIfNeeded()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(openSettingsFromNotification),
            name: .notchOpenSettings,
            object: nil
        )
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let hosting = NSHostingView(rootView: NotchBarView(store: store, aiSessions: aiSessions, prefs: prefs))
            // 固定一个紧凑宽度：自适应 fittingSize 在未布局时返回过小值，会挤掉数字。
            hosting.frame = NSRect(x: 0, y: 0, width: 165, height: 24)
            button.addSubview(hosting)
            button.frame = hosting.frame
        }
        // SwiftUI 视图嵌在状态栏按钮里吞掉了左右键事件，统一用本地监听：
        // 左键弹出通知面板，右键弹出菜单（含三个跳转）。
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp]) { [weak self] event in
            guard let self, let button = self.statusItem.button, let window = button.window else { return event }
            let rect = window.convertToScreen(button.bounds)
            let p = NSEvent.mouseLocation
            guard rect.contains(p) else { return event }
            if event.type == .rightMouseUp {
                self.showContextMenu(button)
            } else {
                self.showNotificationsPanel()
            }
            return nil
        }
        store.aiStatusProvider = { [weak self] in
            guard let self else { return (0, 0) }
            return (self.aiSessions.activeCount, self.aiSessions.pendingApprovals.count + self.aiSessions.pendingQuestions.count)
        }
        store.start()
        hookServer.start(store: aiSessions)
        dbWatcher.onChange = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                await self.store.refresh()
                // 面板开着时同步刷新列表；展开态保留。
                self.panelState.items = NotificationReader.recent()
                self.panelState.loaded = true
            }
        }
        dbWatcher.start()
        ApprovalNotifier.requestAuthorization()
        GlobalHotKey.register { [weak self] in
            Task { @MainActor in self?.showNotificationsPanel() }
        }
        aiSessions.$sessions.combineLatest(aiSessions.$pendingApprovals, aiSessions.$pendingQuestions)
            .dropFirst()
            .sink { [weak self] _, _, _ in
                Task { @MainActor in self?.store.writeWidgetForAI() }
            }
            .store(in: &cancellables)

        // 启动后台静默检查更新：延迟 5 秒，失败或无更新不打扰。
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.checkUpdate(silent: true)
        }
    }

    @objc private func showContextMenu(_ sender: NSStatusBarButton) {
        let menu = NSMenu()
        let permission = NSMenuItem(
            title: "辅助功能：\(AXIsProcessTrusted() ? "已授权" : "未授权")",
            action: nil,
            keyEquivalent: ""
        )
        permission.isEnabled = false
        menu.addItem(permission)
        menu.addItem(.separator())
        let wechat = NSMenuItem(title: "打开微信", action: #selector(openWeChat), keyEquivalent: "1")
        wechat.target = self
        menu.addItem(wechat)
        let ai = NSMenuItem(title: "打开 Qoder", action: #selector(openAI), keyEquivalent: "2")
        ai.target = self
        menu.addItem(ai)
        let ding = NSMenuItem(title: "打开钉钉", action: #selector(openDingTalk), keyEquivalent: "3")
        ding.target = self
        menu.addItem(ding)
        menu.addItem(.separator())
        let refresh = NSMenuItem(title: "立即刷新", action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)
        let panel = NSMenuItem(title: "查看所有通知", action: #selector(showNotificationsPanel), keyEquivalent: "n")
        panel.target = self
        menu.addItem(panel)
        let prefs = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        let auth = NSMenuItem(title: "辅助功能权限…", action: #selector(openAccessibilitySettings), keyEquivalent: "")
        auth.target = self
        menu.addItem(auth)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 Notch", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        // 直接在鼠标位置弹出菜单。原来用 statusItem.menu + performClick 的技巧，
        // 菜单在 performClick 返回后被置 nil，导致右键经常弹不出来。
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func refreshNow() {
        Task { @MainActor in await store.refresh(force: true) }
    }

    @objc private func openWeChat() { launcher.openWeChat() }
    @objc private func openAI() { launcher.openAI() }
    @objc private func openDingTalk() { launcher.openDingTalk() }

    @objc private func showNotificationsPanel() {
        if prefs.useNotchPanel {
            notchPanel.toggle()
            return
        }
        guard let button = statusItem.button else { return }
        if panelPopover == nil {
            let popover = NSPopover()
            popover.behavior = .transient
            let root = NotificationsPanelView(store: store, panelState: panelState, aiSessions: aiSessions)
            let controller = NSHostingController(rootView: root)
            popover.contentViewController = controller
            panelPopover = popover
        }
        guard let popover = panelPopover else { return }
        // 每次打开重新读通知库，并收起所有展开项。
        panelState.items = NotificationReader.recent()
        panelState.loaded = true
        panelState.expanded.removeAll()
        if popover.isShown {
            popover.close()
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    @objc private func openSettingsFromNotification() { openSettings() }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 560),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Notch 设置"
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        // 每次打开都重建内容，让运行状态重新检测（窗口复用时 onAppear 不一定触发）。
        settingsWindow?.contentView = NSHostingView(rootView: SettingsView(
            settings: settings,
            prefs: prefs,
            onToggle: { [weak self] in
                Task { @MainActor in await self?.store.refresh() }
            },
            onInstallHooks: { [weak self] in self?.installHooks() },
            onShowChangelog: { [weak self] in self?.showChangelog() },
            onCheckUpdate: { [weak self] in self?.checkUpdate() }
        ))
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showChangelog() {
        if changelogWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 560),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            window.title = "更新日志"
            window.isReleasedWhenClosed = false
            changelogWindow = window
        }
        guard let window = changelogWindow else { return }
        let text = (try? String(contentsOfFile: Bundle.main.path(forResource: "CHANGELOG", ofType: "md") ?? "",
                                  encoding: .utf8)) ?? "# 更新日志\n\n（未找到 changelog）"
        window.contentView = NSHostingView(rootView: ChangelogView(text: text))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// silent=true：启动后台检查，失败/无更新静默，有新版本且今天没提示才弹。
    private func checkUpdate(silent: Bool = false) {
        UpdateChecker.check { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let info):
                    if let info {
                        if silent && !UpdateChecker.shouldPromptToday { return }
                        let alert = NSAlert()
                        alert.messageText = "发现新版本 \(info.version)"
                        alert.informativeText = info.notes ?? "有新版本可用，是否前往下载？"
                        alert.addButton(withTitle: "前往下载")
                        alert.addButton(withTitle: "取消")
                        if alert.runModal() == .alertFirstButtonReturn,
                           let url = URL(string: info.url) {
                            NSWorkspace.shared.open(url)
                        }
                        if silent { UpdateChecker.markPrompted() }
                    } else if !silent {
                        let alert = NSAlert()
                        alert.messageText = "已是最新版本"
                        alert.informativeText = UpdateChecker.feedURL.isEmpty
                            ? "未配置更新源，请在「关于」里填写 JSON 更新源 URL。"
                            : "当前已是最新版本。"
                        alert.addButton(withTitle: "好")
                        alert.runModal()
                    }
                case .failure(let error):
                    if !silent {
                        let alert = NSAlert()
                        alert.messageText = "检查更新失败"
                        alert.informativeText = error.localizedDescription
                        alert.addButton(withTitle: "好")
                        alert.runModal()
                    }
                }
            }
        }
    }

    private func installHooks() {
        // 由设置窗口触发：把 hook 命令追加进 Claude/Codex/Qoder 配置，保留现有 hook。
        guard let script = Bundle.main.path(forResource: "notch-hook-install", ofType: "py") else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        task.arguments = [script, "--apply"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        do { try task.run() } catch { return }
        task.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        let alert = NSAlert()
        alert.messageText = "Hook 安装\(task.terminationStatus == 0 ? "完成" : "失败")"
        alert.informativeText = String(output.suffix(500))
        alert.runModal()
    }

    @objc private func openAccessibilitySettings() {
        guard let url = URL(string: Config.accessibilitySettingsURL) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func applicationDidBecomeActive() {
        Task { @MainActor in await store.refresh() }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func showPermissionOnboardingIfNeeded() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(opts)
        guard !trusted else { return }
        // 主动弹系统授权对话框，让 tccd 为当前二进制建立授权记录。
        let alert = NSAlert()
        alert.messageText = "需要辅助功能权限"
        alert.informativeText = "请在刚弹出的系统对话框中点「好」，再到「系统设置 → 隐私与安全性 → 辅助功能」勾选 Notch。读数依赖这项权限，勾选后数字会自动更新。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn {
            openAccessibilitySettings()
        }
    }
}
