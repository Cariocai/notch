import AppKit

/// 全局快捷键 ⌥⇧A 打开通知面板（用全局事件监听，已依赖辅助功能权限）。
enum GlobalHotKey {
    static func register(handler: @escaping () -> Void) {
        _ = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { event in
            // keyCode 0 = A。option+shift 组合。
            guard event.keyCode == 0 else { return }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags.contains([.option, .shift]) else { return }
            handler()
        }
    }
}
