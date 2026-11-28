import XCTest
@testable import NotificationIsland

final class ModelsTests: XCTestCase {
    func testSnapshotSetAndRead() {
        var s = UnreadSnapshot()
        XCTAssertNil(s[.wechat])
        s.set(.wechat, 3)
        XCTAssertEqual(s[.wechat], 3)
        XCTAssertNil(s[.dingtalk])
    }

    func testAllCasesCount() {
        XCTAssertEqual(NotificationSource.allCases.count, 3)
    }
}
