import Foundation
import Combine

/// 用量统计：聚合 Claude Code 会话 jsonl 的 token 使用 + DSH 的 decodeTokens。
/// 数据来源为公开格式（~/.claude/projects/**/*.jsonl 的 usage 字段），不依赖 Vibe Island。
@MainActor
final class UsageStore: ObservableObject {
    struct ModelUsage: Identifiable {
        let id: String          // 模型名
        var input: Int = 0
        var output: Int = 0
        var cacheRead: Int = 0
        var messages: Int = 0
        var totalTokens: Int { input + output + cacheRead }
    }

    @Published var models: [ModelUsage] = []
    @Published var claudeSessions: Int = 0
    @Published var dshTokens: Int = 0
    @Published var refreshedAt: Date?

    private let claudeProjects = NSHomeDirectory() + "/.claude/projects"

    /// 从 jsonl 聚合用量。限制：每个文件只读末尾 400 行，避免大文件卡顿。
    func refresh(dshStats: [String]) {
        var byModel: [String: ModelUsage] = [:]
        var sessionCount = 0

        if let files = try? FileManager.default.contentsOfDirectory(atPath: claudeProjects) {
            for dir in files where dir.hasPrefix("-") {
                let dirPath = claudeProjects + "/" + dir
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: dirPath, isDirectory: &isDir), isDir.boolValue else { continue }
                guard let jsons = try? FileManager.default.contentsOfDirectory(atPath: dirPath) else { continue }
                for file in jsons where file.hasSuffix(".jsonl") {
                    let path = dirPath + "/" + file
                    // 跳过超过 7 天未修改的文件。
                    if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
                       let mtime = attrs[.modificationDate] as? Date,
                       Date().timeIntervalSince(mtime) > 7 * 86400 { continue }
                    sessionCount += 1
                    parseJSONL(path, into: &byModel)
                }
            }
        }

        // DSH：从已有 stats 里累加 decodeTokens。
        var dshTotal = 0
        for raw in dshStats {
            guard let d = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            dshTotal += (obj["decodeTokens"] as? Int) ?? 0
        }

        models = byModel.values.sorted { $0.totalTokens > $1.totalTokens }
        claudeSessions = sessionCount
        dshTokens = dshTotal
        refreshedAt = Date()
    }

    private func parseJSONL(_ path: String, into byModel: inout [String: ModelUsage]) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let text = String(data: data, encoding: .utf8) else { return }
        // 只保留末尾 400 行。
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let tail = lines.suffix(400)
        for line in tail {
            guard let ld = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: ld) as? [String: Any],
                  let usage = obj["usage"] as? [String: Any] else { continue }
            let model = (obj["model"] as? String) ?? "unknown"
            if model == "<synthetic>" { continue }
            let input = (usage["input_tokens"] as? Int) ?? 0
            let output = (usage["output_tokens"] as? Int) ?? 0
            let cache = (usage["cache_read_input_tokens"] as? Int) ?? 0
            var u = byModel[model] ?? ModelUsage(id: model)
            u.input += input
            u.output += output
            u.cacheRead += cache
            u.messages += 1
            byModel[model] = u
        }
    }

    var totalTokens: Int {
        models.reduce(0) { $0 + $1.totalTokens } + dshTokens
    }
}
