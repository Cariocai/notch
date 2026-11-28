import AppKit
import SwiftUI
import Combine

/// 伪刘海屏面板：从屏幕顶部中央展开的 borderless 置顶窗口，取代 popover。
@MainActor
final class NotchPanelController {
    private var panel: NSPanel?
    private var outsideMonitor: Any?
    private let store: NotificationStore
    private let panelState: NotificationPanelState
    private let aiSessions: AISessionStore
    private let usageStore: UsageStore
    private var isShown = false

    private let panelWidth: CGFloat = 680
    private let minPanelHeight: CGFloat = 200
    private var cancellables = Set<AnyCancellable>()

    /// 面板出现在鼠标所在屏幕（多显示器）；找不到退回主屏。
    private func targetScreen() -> NSScreen? {
        let loc = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(loc) }) {
            return screen
        }
        return NSScreen.main
    }

    /// 面板高度随内容变化：会话越多越高，展开详情时更高，设屏幕上限。
    private func desiredHeight(screen: NSScreen) -> CGFloat {
        let sessions = aiSessions.sessions.count
        let collapsed = 44 + 40 + 24          // 标题栏 + 通知折叠栏 + padding
        let perSession: CGFloat = 48          // 折叠态会话行
        let expandedExtra: CGFloat = panelState.expandedSessionID == nil ? 0 : 160
        // 通知展开：搜索框+按钮约 40px，每条约 30px，上限 250（超出内部滚动）。
        let notificationExtra: CGFloat = panelState.showNotificationsExpanded
            ? min(40 + CGFloat(panelState.items.count) * 30, 250) : 0
        let raw = CGFloat(collapsed) + CGFloat(sessions) * perSession + expandedExtra + notificationExtra
        return min(max(raw, minPanelHeight), screen.frame.height - 80)
    }

    init(store: NotificationStore, panelState: NotificationPanelState, aiSessions: AISessionStore, usageStore: UsageStore) {
        self.store = store
        self.panelState = panelState
        self.aiSessions = aiSessions
        self.usageStore = usageStore
        // 会话展开/收起、会话数变化时，动态调整面板高度。
        panelState.$expandedSessionID
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resizeIfShown() }
            .store(in: &cancellables)
        panelState.$showNotificationsExpanded
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resizeIfShown() }
            .store(in: &cancellables)
        panelState.$items
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resizeIfShown() }
            .store(in: &cancellables)
        aiSessions.$sessions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resizeIfShown() }
            .store(in: &cancellables)
    }

    private func resizeIfShown() {
        guard isShown, let panel, let screen = targetScreen() else { return }
        let h = desiredHeight(screen: screen)
        let f = NSRect(x: panel.frame.minX,
                       y: screen.frame.maxY - 30 - h,
                       width: panelWidth, height: h)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            panel.animator().setFrame(f, display: true)
        }
    }

    func toggle() { isShown ? hide() : show() }

    func show() {
        guard let screen = targetScreen() else { return }
        // 每次打开重新读通知库、收起展开项（与原 popover 行为一致）。
        panelState.items = NotificationReader.recent()
        panelState.loaded = true
        panelState.expanded.removeAll()
        panelState.expandedSessionID = nil
        panelState.showNotificationsExpanded = false
        // 刷新用量统计（聚合 Claude jsonl + DSH stats）。
        usageStore.refresh(dshStats: aiSessions.sessions.compactMap { $0.stats })

        let screenFrame = screen.frame
        let x = screenFrame.midX - panelWidth / 2
        // AX 坐标 y 从顶部算；AppKit 从底部算。贴屏幕顶部（菜单栏下方让出 30pt）。
        let topInset: CGFloat = 30
        let height = desiredHeight(screen: screen)
        let fullFrame = NSRect(
            x: x,
            y: screenFrame.maxY - topInset - height,
            width: panelWidth,
            height: height
        )
        let collapsed = NSRect(x: x, y: fullFrame.maxY - 6, width: panelWidth, height: 6)

        if panel == nil {
            let p = NSPanel(
                contentRect: collapsed,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.isReleasedWhenClosed = false
            let root = VibePanelView(store: store, panelState: panelState, aiSessions: aiSessions, usageStore: usageStore)
            p.contentView = NSHostingView(rootView: root)
            panel = p
        }
        guard let panel else { return }

        // 点击面板外部关闭（global monitor 只监听不拦截；面板内点击由 SwiftUI 处理）。
        if outsideMonitor == nil {
            outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                guard let self, self.isShown else { return }
                let loc = NSEvent.mouseLocation
                if let frame = self.panel?.frame, frame.contains(loc) { return }
                Task { @MainActor in self.hide() }
            }
        }

        panel.setFrame(collapsed, display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        isShown = true
        // 从刘海向下展开 + 淡入。
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(fullFrame, display: true)
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        guard let panel, isShown else { return }
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.16
            $0.timingFunction = CAMediaTimingFunction(name: .easeIn)
            let collapsed = NSRect(
                x: panel.frame.minX,
                y: panel.frame.maxY - 6,
                width: panelWidth,
                height: 6
            )
            panel.animator().setFrame(collapsed, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                panel.orderOut(nil)
                self?.isShown = false
            }
        })
    }
}

