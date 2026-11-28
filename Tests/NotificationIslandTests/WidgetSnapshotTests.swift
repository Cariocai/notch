import XCTest
@testable import NotificationIsland

final class WidgetSnapshotTests: XCTestCase {
    func testCodableRoundTrip() throws {
        let original = WidgetSnapshot(wechat: 3, aiSession: 2, dingtalk: 99, savedAt: Date())
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testStaleDetection() {
        let fresh = WidgetSnapshot(wechat: 0, aiSession: 0, dingtalk: 0, savedAt: Date())
        XCTAssertFalse(fresh.isStale)
        let stale = WidgetSnapshot(wechat: 0, aiSession: 0, dingtalk: 0,
                                   savedAt: Date().addingTimeInterval(-3600))
        XCTAssertTrue(stale.isStale)
    }

    func testSaveAndLoad() {
        // 测试进程无 App Group entitlement，直接写共享容器会被 TCC 拒绝；
        // 注入临时 URL 只验证 Codable 落盘/读回逻辑本身。
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WidgetSnapshotTests-\(UUID().uuidString)")
        WidgetSnapshot.fileURLOverride = tempDir.appendingPathComponent("snapshot.json")
        defer {
            WidgetSnapshot.fileURLOverride = nil
            try? FileManager.default.removeItem(at: tempDir)
        }

        let payload = WidgetSnapshot(wechat: 7, aiSession: 1, dingtalk: 42, savedAt: Date())
        XCTAssertTrue(payload.save())
        let loaded = WidgetSnapshot.load()
        XCTAssertEqual(loaded.wechat, 7)
        XCTAssertEqual(loaded.aiSession, 1)
        XCTAssertEqual(loaded.dingtalk, 42)
    }
}
