import XCTest
@testable import NotificationIsland

final class AIAdapterTests: XCTestCase {
    func testActiveToolsMatchesBundleID() {
        let tools = AIAdapter.activeTools(
            bundleIDs: ["com.tencent.workbuddy.mac"],
            processNames: []
        )
        XCTAssertEqual(tools, ["workbuddy"])
    }

    func testActiveToolsMatchesProcessName() {
        let tools = AIAdapter.activeTools(
            bundleIDs: [],
            processNames: ["codex", "codex", "codex"]
        )
        XCTAssertEqual(tools, ["codex"])
    }

    func testActiveToolsCountsEachToolOnce() {
        let tools = AIAdapter.activeTools(
            bundleIDs: ["com.qoder.app", "com.tencent.workbuddy.mac"],
            processNames: ["codex", "codex"]
        )
        XCTAssertEqual(tools.count, 3)
    }

    func testActiveToolsRespectsEnabledNames() {
        let tools = AIAdapter.activeTools(
            bundleIDs: ["com.tencent.workbuddy.mac", "com.qoder.app"],
            processNames: ["codex"],
            enabledNames: ["workbuddy"]
        )
        XCTAssertEqual(tools, ["workbuddy"])
    }

    func testActiveToolsIgnoresUnrelatedProcesses() {
        let tools = AIAdapter.activeTools(
            bundleIDs: ["com.apple.finder"],
            processNames: ["bash", "zsh", "chrome_crashpad_handler"]
        )
        XCTAssertTrue(tools.isEmpty)
    }

    func testFetchReturnsSuccessWithRunningTools() async {
        let value = await AIAdapter().fetch()
        guard case .success = value else { return XCTFail("expected success") }
    }
}
