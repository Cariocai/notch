import Foundation
import Combine

/// 免打扰 / 动效等偏好，存 UserDefaults。
final class PreferencesStore: ObservableObject {
    @Published var dndEnabled: Bool {
        didSet { UserDefaults.standard.set(dndEnabled, forKey: "dndEnabled") }
    }
    @Published var dndStart: Int {
        didSet { UserDefaults.standard.set(dndStart, forKey: "dndStart") }
    }
    @Published var dndEnd: Int {
        didSet { UserDefaults.standard.set(dndEnd, forKey: "dndEnd") }
    }
    @Published var notifyFlash: Bool {
        didSet { UserDefaults.standard.set(notifyFlash, forKey: "notifyFlash") }
    }
    /// 面板样式：true=屏幕顶部伪刘海屏，false=经典菜单栏 popover。
    @Published var useNotchPanel: Bool {
        didSet { UserDefaults.standard.set(useNotchPanel, forKey: "useNotchPanel") }
    }

    init() {
        let defaults = UserDefaults.standard
        dndEnabled = defaults.bool(forKey: "dndEnabled")
        dndStart = defaults.object(forKey: "dndStart") as? Int ?? 22 * 60
        dndEnd = defaults.object(forKey: "dndEnd") as? Int ?? 8 * 60
        notifyFlash = defaults.object(forKey: "notifyFlash") as? Bool ?? true
        useNotchPanel = defaults.object(forKey: "useNotchPanel") as? Bool ?? true
    }

    var isInDND: Bool {
        guard dndEnabled else { return false }
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let minutes = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        if dndStart <= dndEnd { return minutes >= dndStart && minutes < dndEnd }
        return minutes >= dndStart || minutes < dndEnd  // 跨午夜
    }
}
