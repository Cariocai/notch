import Foundation

enum UnreadValue: Equatable, Sendable {
    case success(Int)       // 精确未读数
    case overflow(Int)      // 角标溢出（如 99+），实际数量大于等于该值
    case unavailable
}

// 采集会在后台线程并发执行，适配器必须可安全跨线程传递。
protocol AppAdapter: Sendable {
    var source: NotificationSource { get }
    func fetch() async -> UnreadValue
}
