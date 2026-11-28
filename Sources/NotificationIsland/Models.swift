import Foundation

enum NotificationSource: String, CaseIterable, Identifiable, Sendable {
    case wechat, aiSession, dingtalk
    var id: String { rawValue }
}

struct UnreadSnapshot: Equatable {
    private var storage: [NotificationSource: Int] = [:]
    private var overflowSources: Set<NotificationSource> = []
    subscript(source: NotificationSource) -> Int? { storage[source] }
    mutating func set(_ source: NotificationSource, _ value: Int, overflow: Bool = false) {
        storage[source] = value
        if overflow { overflowSources.insert(source) } else { overflowSources.remove(source) }
    }
    func isOverflow(_ source: NotificationSource) -> Bool { overflowSources.contains(source) }
}
