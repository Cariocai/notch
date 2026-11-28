import Foundation
import AppKit
import ApplicationServices

enum MenuBarBadgeReader {
    static func unread(for bundleID: String) -> UnreadValue {
        // 应用已退出＝确实没有未读；不能沿用退出前残留的旧数字。
        guard let app = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == bundleID
        }) else {
            return .success(0)
        }
        // 拿不到额外菜单栏通常是没授权，明确区分「读不到」和「读到 0」。
        guard let raw = attribute(
            AXUIElementCreateApplication(app.processIdentifier),
            kAXExtrasMenuBarAttribute as CFString
        ), CFGetTypeID(raw) == AXUIElementGetTypeID() else {
            return .unavailable
        }
        let bar = raw as! AXUIElement
        var titles: [String?] = []
        var visited = 0
        collectTitles(bar, into: &titles, visited: &visited, depth: 0)
        let total = badgeTotal(titles)
        // 任一角标带 + 就是溢出（99+ 表示至少 99，不是恰好 99）。
        let isOverflow = titles.contains { title in
            guard let t = title else { return false }
            return t.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("+")
        }
        return isOverflow ? .overflow(total) : .success(total)
    }

    static func parseUnreadTitle(_ title: String?) -> Int? {
        guard let title else { return nil }
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let overflow = value.hasSuffix("+")
        let digits = overflow ? String(value.dropLast()) : value
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber), let n = Int(digits), n > 0 else { return nil }
        return n
    }

    static func badgeTotal(_ titles: [String?]) -> Int {
        titles.compactMap(parseUnreadTitle).reduce(0, +)
    }

    static func shouldTraverse(visited: Int, depth: Int) -> Bool {
        visited < Config.axMaxNodes && depth < Config.axMaxDepth
    }

    static func isDropdownMenu(_ role: String?) -> Bool {
        role == (kAXMenuRole as String)
    }

    private static func collectTitles(_ element: AXUIElement, into titles: inout [String?], visited: inout Int, depth: Int) {
        guard shouldTraverse(visited: visited, depth: depth) else { return }
        visited += 1
        let role = attribute(element, kAXRoleAttribute as CFString) as? String
        // 下拉菜单里是菜单项文字，不是角标。整棵子树跳过，既避免误读也省下节点预算。
        guard !isDropdownMenu(role) else { return }
        titles.append(attribute(element, kAXTitleAttribute as CFString) as? String)
        guard let children = attribute(element, kAXChildrenAttribute as CFString) as? [AXUIElement] else { return }
        for child in children { collectTitles(child, into: &titles, visited: &visited, depth: depth + 1) }
    }

    private static func attribute(_ element: AXUIElement, _ key: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key, &value) == .success else { return nil }
        return value
    }
}
