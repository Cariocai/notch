import Foundation
import AppKit
import Darwin

struct AIAdapter: AppAdapter {
    let source: NotificationSource = .aiSession

    func fetch() async -> UnreadValue {
        let bundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let names = Self.runningProcessNames()
        return .success(Self.activeTools(
            bundleIDs: bundleIDs,
            processNames: names,
            enabledNames: AISettingsStore.readEnabledNames()
        ).count)
    }

    static func activeTools(
        bundleIDs: Set<String>,
        processNames: Set<String>,
        enabledNames: Set<String> = Set(Config.aiTools.map(\.name))
    ) -> Set<String> {
        Set(Config.aiTools.filter { tool in
            enabledNames.contains(tool.name) && (
                tool.bundleIDs.contains(where: bundleIDs.contains)
                    || tool.processNames.contains(where: processNames.contains)
            )
        }.map(\.name))
    }

    // CLI 工具没有 bundle ID，用 sysctl 枚举进程名；不依赖 ps，也不起子进程。
    // 不用 libproc 的 proc_name：它在部分环境下返回成功却不写缓冲区，静默读不到名字。
    private static func runningProcessNames() -> Set<String> {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size: size_t = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.size)
        guard sysctl(&mib, UInt32(mib.count), &procs, &size, nil, 0) == 0 else { return [] }
        return Set(procs.compactMap { proc in
            withUnsafeBytes(of: proc.kp_proc.p_comm) { raw in
                let name = String(cString: raw.baseAddress!.assumingMemoryBound(to: CChar.self))
                return name.isEmpty ? nil : name
            }
        })
    }
}
