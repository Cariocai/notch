import XCTest
@testable import NotificationIsland

final class MenuBarBadgeReaderTests: XCTestCase {
    func testParsePlainNumber() {
        XCTAssertEqual(MenuBarBadgeReader.parseUnreadTitle(" 1"), 1)
        XCTAssertEqual(MenuBarBadgeReader.parseUnreadTitle("12"), 12)
    }

    func testParseOverflow() {
        XCTAssertEqual(MenuBarBadgeReader.parseUnreadTitle("99+"), 99)
    }

    func testParseIgnoresNonNumber() {
        XCTAssertNil(MenuBarBadgeReader.parseUnreadTitle("微信"))
        XCTAssertNil(MenuBarBadgeReader.parseUnreadTitle(""))
        XCTAssertNil(MenuBarBadgeReader.parseUnreadTitle(nil))
        XCTAssertNil(MenuBarBadgeReader.parseUnreadTitle("0"))
        XCTAssertNil(MenuBarBadgeReader.parseUnreadTitle("1.新客服系统.docx"))
    }

    func testBadgeTotalSumsAllBadges() {
        XCTAssertEqual(MenuBarBadgeReader.badgeTotal([" 3", "99+", "微信", nil, "2"]), 104)
        XCTAssertEqual(MenuBarBadgeReader.badgeTotal([]), 0)
    }

    func testDropdownMenuIsNotABadgeSource() {
        XCTAssertTrue(MenuBarBadgeReader.isDropdownMenu("AXMenu"))
        XCTAssertFalse(MenuBarBadgeReader.isDropdownMenu("AXMenuBarItem"))
        XCTAssertFalse(MenuBarBadgeReader.isDropdownMenu("AXMenuBar"))
        XCTAssertFalse(MenuBarBadgeReader.isDropdownMenu(nil))
    }

    func testTraversalStopsAtNodeLimit() {
        XCTAssertTrue(MenuBarBadgeReader.shouldTraverse(visited: 0, depth: 0))
        XCTAssertTrue(MenuBarBadgeReader.shouldTraverse(visited: 299, depth: 3))
        XCTAssertFalse(MenuBarBadgeReader.shouldTraverse(visited: 300, depth: 3))
        XCTAssertFalse(MenuBarBadgeReader.shouldTraverse(visited: 10, depth: 6))
    }

    func testAppNotRunningMeansZeroUnread() {
        XCTAssertEqual(
            MenuBarBadgeReader.unread(for: "com.definitely.not.installed.notification-island-test"),
            .success(0)
        )
    }
}
