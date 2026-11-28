import Foundation
import Combine

// 用户在设置窗口里开关要统计哪些 AI 工具。存 UserDefaults，适配器在后台轮询时直接读。
final class AISettingsStore: ObservableObject {
    static let storageKey = "enabledAITools"

    @Published var enabledNames: Set<String> {
        didSet { UserDefaults.standard.set(Array(enabledNames), forKey: Self.storageKey) }
    }

    init() {
        if let saved = UserDefaults.standard.stringArray(forKey: Self.storageKey) {
            enabledNames = Set(saved)
        } else {
            enabledNames = Set(Config.aiTools.map(\.name))
        }
    }

    static func readEnabledNames() -> Set<String> {
        guard let saved = UserDefaults.standard.stringArray(forKey: storageKey) else {
            return Set(Config.aiTools.map(\.name))
        }
        return Set(saved)
    }

    func isEnabled(_ name: String) -> Bool { enabledNames.contains(name) }

    func setEnabled(_ name: String, _ enabled: Bool) {
        if enabled { enabledNames.insert(name) } else { enabledNames.remove(name) }
    }
}
