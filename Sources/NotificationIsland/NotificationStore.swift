import Foundation
import Combine
#if canImport(WidgetKit)
import WidgetKit
#endif

@MainActor
final class NotificationStore: ObservableObject {
    @Published private(set) var snapshot = UnreadSnapshot()
    private let adapters: [AppAdapter]
    var aiStatusProvider: (() -> (active: Int, pending: Int))?

    private var timer: Timer?
    private var isRefreshing = false
    private var unavailableLogged: Set<NotificationSource> = []
    private var lastRefresh = Date.distantPast

    init(adapters: [AppAdapter]) {
        self.adapters = adapters
    }

    /// 短时去重：轮询与 WAL 事件可能在 1 秒内同时触发，避免重复读取导致数字闪动。
    /// force=true 用于「立即刷新」手动操作。
    func refresh(force: Bool = false) async {
        guard !isRefreshing else { return }
        if !force, Date().timeIntervalSince(lastRefresh) < 1.5 { return }
        lastRefresh = Date()
        isRefreshing = true
        defer { isRefreshing = false }

        // AX 读取和文件遍历都是同步阻塞调用。放到后台并发执行，主线程只负责写快照，
        // 否则每 5 秒会在 @MainActor 上卡一次菜单栏。
        let adapters = self.adapters
        let results = await Task.detached(priority: .utility) {
            await withTaskGroup(of: (NotificationSource, UnreadValue).self) { group in
                for adapter in adapters {
                    group.addTask {
                        let value = await adapter.fetch()
                        return (adapter.source, value)
                    }
                }
                var collected: [(NotificationSource, UnreadValue)] = []
                for await result in group { collected.append(result) }
                return collected
            }
        }.value

        for (source, value) in results {
            switch value {
            case .success(let n):
                unavailableLogged.remove(source)
                guard snapshot[source] != n || snapshot.isOverflow(source) else { continue }
                snapshot.set(source, n, overflow: false)
                Log.info("\(source.rawValue) = \(n)")
            case .overflow(let n):
                unavailableLogged.remove(source)
                guard snapshot[source] != n || !snapshot.isOverflow(source) else { continue }
                snapshot.set(source, n, overflow: true)
                Log.info("\(source.rawValue) = \(n)+")
            case .unavailable:
                // 只在状态变化时记一条，避免每轮轮询刷屏；排错时用 log show 即可查。
                if unavailableLogged.insert(source).inserted {
                    Log.warn("\(source.rawValue) 读取失败：辅助功能权限或应用状态异常")
                }
            }
        }
        writeWidgetSnapshot()
    }

    func writeWidgetForAI() { writeWidgetSnapshot() }

    private func writeWidgetSnapshot() {
        let ai = aiStatusProvider?() ?? (0, 0)
        let payload = WidgetSnapshot(
            wechat: snapshot[.wechat] ?? 0,
            aiSession: snapshot[.aiSession] ?? 0,
            dingtalk: snapshot[.dingtalk] ?? 0,
            aiActive: ai.0,
            aiPending: ai.1,
            savedAt: Date()
        )
        if !payload.save() {
            Log.warn("Widget 快照写入失败")
            return
        }
        // 主动通知 WidgetKit 重新取 timeline，否则组件库可能一直显示添加时的旧值/占位。
        // WidgetKit 有刷新预算限制，这里只在快照真正变化后由上层调用，频率可控。
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Config.pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        Task { await refresh() }
    }
}
