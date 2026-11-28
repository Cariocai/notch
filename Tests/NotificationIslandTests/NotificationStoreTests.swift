import XCTest
@testable import NotificationIsland

actor MockAdapter: AppAdapter {
    nonisolated let source: NotificationSource
    var value: UnreadValue
    private(set) var fetchCallCount = 0

    init(source: NotificationSource, value: UnreadValue) {
        self.source = source
        self.value = value
    }

    func update(_ newValue: UnreadValue) { value = newValue }

    func fetch() async -> UnreadValue {
        fetchCallCount += 1
        return value
    }
}

@MainActor
final class NotificationStoreTests: XCTestCase {
    func testRefreshUpdatesSnapshot() async {
        let a = MockAdapter(source: .wechat, value: .success(3))
        let b = MockAdapter(source: .dingtalk, value: .success(0))
        let store = NotificationStore(adapters: [a, b])
        await store.refresh(force: true)
        XCTAssertEqual(store.snapshot[.wechat], 3)
        XCTAssertEqual(store.snapshot[.dingtalk], 0)
        let aCalls = await a.fetchCallCount
        let bCalls = await b.fetchCallCount
        XCTAssertEqual(aCalls, 1)
        XCTAssertEqual(bCalls, 1)
    }

    func testRefreshKeepsLastValueOnUnavailable() async {
        let a = MockAdapter(source: .wechat, value: .success(5))
        let store = NotificationStore(adapters: [a])
        await store.refresh(force: true)
        await a.update(.unavailable)
        await store.refresh(force: true)
        XCTAssertEqual(store.snapshot[.wechat], 5)
    }

    func testRefreshRecoversAfterUnavailable() async {
        let a = MockAdapter(source: .wechat, value: .unavailable)
        let store = NotificationStore(adapters: [a])
        await store.refresh(force: true)
        XCTAssertNil(store.snapshot[.wechat])
        await a.update(.success(2))
        await store.refresh(force: true)
        XCTAssertEqual(store.snapshot[.wechat], 2)
    }

    func testRefreshDoesNotRewriteUnchangedValues() async {
        let a = MockAdapter(source: .wechat, value: .success(7))
        let store = NotificationStore(adapters: [a])
        await store.refresh(force: true)
        await store.refresh(force: true)
        XCTAssertEqual(store.snapshot[.wechat], 7)
        let calls = await a.fetchCallCount
        XCTAssertEqual(calls, 2)
    }
}
