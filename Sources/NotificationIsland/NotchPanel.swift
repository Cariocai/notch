import AppKit
import SwiftUI

/// 伪刘海屏面板：从屏幕顶部中央展开的 borderless 置顶窗口，取代 popover。
@MainActor
final class NotchPanelController {
    private var panel: NSPanel?
    private var outsideMonitor: Any?
    private let store: NotificationStore
    private let panelState: NotificationPanelState
    private let aiSessions: AISessionStore
    private var isShown = false

    private let panelWidth: CGFloat = 680
    private let panelHeight: CGFloat = 580

    init(store: NotificationStore, panelState: NotificationPanelState, aiSessions: AISessionStore) {
        self.store = store
        self.panelState = panelState
        self.aiSessions = aiSessions
    }

    func toggle() { isShown ? hide() : show() }

    func show() {
        guard let screen = NSScreen.main else { return }
        // 每次打开重新读通知库、收起展开项（与原 popover 行为一致）。
        panelState.items = NotificationReader.recent()
        panelState.loaded = true
        panelState.expanded.removeAll()

        let screenFrame = screen.frame
        let x = screenFrame.midX - panelWidth / 2
        // AX 坐标 y 从顶部算；AppKit 从底部算。贴屏幕顶部（菜单栏下方让出 30pt 给刘海）。
        let topInset: CGFloat = 30
        let fullFrame = NSRect(
            x: x,
            y: screenFrame.maxY - topInset - panelHeight,
            width: panelWidth,
            height: panelHeight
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
            let root = VibePanelView(store: store, panelState: panelState, aiSessions: aiSessions)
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

