import Foundation

struct AITool: Hashable {
    let name: String
    let displayName: String
    let bundleIDs: [String]
    let processNames: [String]
}

enum Config {
    static let pollInterval: TimeInterval = 5
    // GUI 应用按 bundle ID 识别；CLI 工具按进程名识别。同一工具开多个实例只算一个。
    static let aiTools: [AITool] = [
        AITool(name: "qoder", displayName: "Qoder", bundleIDs: ["com.qoder.app"], processNames: []),
        AITool(name: "workbuddy", displayName: "WorkBuddy", bundleIDs: ["com.tencent.workbuddy.mac"], processNames: []),
        AITool(name: "codex", displayName: "Codex", bundleIDs: [], processNames: ["codex"]),
        AITool(name: "claude", displayName: "Claude Code", bundleIDs: ["com.anthropic.claude"], processNames: ["claude"]),
        AITool(name: "cursor", displayName: "Cursor", bundleIDs: ["com.todesktop.230313mzl4w4u92"], processNames: []),
        AITool(name: "trae", displayName: "Trae", bundleIDs: ["com.trae-cn.trae"], processNames: []),
        AITool(name: "codebuddy", displayName: "CodeBuddy", bundleIDs: ["com.tencent.codebuddy"], processNames: [])
    ]
    static let axMaxNodes = 300
    static let axMaxDepth = 6
    static let accessibilitySettingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    static let dingBundleID = "com.alibaba.DingTalkMac"
    static let wechatBundleID = "com.tencent.xinWeChat"
    static let aiBundleID = "com.qoder.app"
}
