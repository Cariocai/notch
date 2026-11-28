import Foundation
import Combine

struct AISession: Identifiable, Equatable, Codable {
    /// Vibe Island 风格的细粒度状态。
    enum Status: String, Codable {
        case thinking, runningTool, waitingForInput, waitingApproval, question
        case compacting, interrupted, ready, done, idle, running

        /// 是否处于"进行中"（转圈动效、无灯）。
        var isActive: Bool {
            switch self {
            case .thinking, .runningTool, .compacting, .running: return true
            default: return false
            }
        }
        /// 中文标签（对齐 Vibe Island）。
        var label: String {
            switch self {
            case .thinking: return "思考中"
            case .runningTool: return "执行工具"
            case .waitingForInput: return "等待输入"
            case .waitingApproval: return "等待审批"
            case .question: return "等待回答"
            case .compacting: return "压缩上下文"
            case .interrupted: return "已中断"
            case .ready: return "就绪"
            case .done: return "已结束"
            case .idle: return "空闲"
            case .running: return "运行中"
            }
        }
    }

    let id: String
    var tool: String
    var project: String
    var cwd: String
    var status: Status
    var lastAction: String
    var updatedAt: Date
    var tty: String?
    var terminalApp: String?
    var model: String?
    var stats: String?     // DSH 会话统计（轮次/耗时/token）
    var title: String?     // 会话标题（如 "work · hi"）
    var reasoningEffort: String?
    var lastReply: String? // AI 最近回复摘要
    var lastUserMessage: String? // 用户最后一条真实输入（不被工具动作覆盖）
    var toolsJSON: String? // 最近工具调用名（JSON 数组）
    var toolCount: Int = 0
    var subagents: Int = 0
    var activity: String?  // 当前活动中文描述（如"读取中"）
    var subagentInfo: String?  // 子 Agent 详情（JSON 数组：[{name,status}]）
    var backgroundTasks: String? // 后台任务（JSON 数组：[{name,status}]）
    var needsAttention: Bool = false // 需要注意（等待审批/问答超时或异常）

    static func == (a: AISession, b: AISession) -> Bool {
        a.id == b.id && a.tool == b.tool && a.project == b.project
            && a.status == b.status && a.lastAction == b.lastAction
            && a.updatedAt == b.updatedAt && a.tty == b.tty && a.stats == b.stats
            && a.title == b.title && a.model == b.model
            && a.reasoningEffort == b.reasoningEffort && a.lastReply == b.lastReply
            && a.toolsJSON == b.toolsJSON && a.toolCount == b.toolCount && a.subagents == b.subagents
            && a.lastUserMessage == b.lastUserMessage && a.activity == b.activity
            && a.subagentInfo == b.subagentInfo && a.backgroundTasks == b.backgroundTasks
            && a.needsAttention == b.needsAttention
    }
}

struct PendingApproval: Identifiable {
    let id: String
    let sessionID: String
    let tool: String
    let description: String
    let cwd: String
}

/// DSH ask_user_question：一个问题 + 可选项 + 自定义输入。
struct QuestionOption: Identifiable, Equatable, Sendable {
    var id: String { label }
    let label: String
    let detail: String?
}

/// 从插件 JSON 解析出的原始问题（构造 PendingQuestion 用）。
struct ParsedQuestion {
    let id: String
    let question: String
    let detail: String?
    let header: String?
    let options: [QuestionOption]
    let multiSelect: Bool
}

struct PendingQuestion: Identifiable {
    let id: String          // 问题 id（caller 提供，答复时原样回传）
    let sessionID: String
    let callId: String?     // DSH 工具调用 id，用于在别处结算时精确清除
    let question: String
    let detail: String?
    let header: String?
    let options: [QuestionOption]
    let multiSelect: Bool
}

/// AI 会话状态 + 审批等待。hook 事件切到主线程更新这里；审批用 continuation 阻塞 hook CLI。
@MainActor
final class AISessionStore: ObservableObject {
    @Published var sessions: [AISession] = [] {
        didSet { persistSessions() }
    }
    enum ApprovalMode: String, Codable {
        case manual   // 每个操作手动审批
        case auto     // 自动模式：Claude 自己判断
        case bypass   // 跳过所有权限检查
    }

    @Published var approvalMode: ApprovalMode = {
        let raw = UserDefaults.standard.string(forKey: "notch.approval.mode") ?? "manual"
        return ApprovalMode(rawValue: raw) ?? .manual
    }() {
        didSet { UserDefaults.standard.set(approvalMode.rawValue, forKey: "notch.approval.mode") }
    }

    @Published var pendingApprovals: [PendingApproval] = []
    @Published var pendingQuestions: [PendingQuestion] = []
    @Published var archivedIDs: Set<String> = []
    @Published var archivedSessions: [AISession] = [] {
        didSet { persistArchived() }
    }

    private var decisions: [String: CheckedContinuation<String, Never>] = [:]
    private let archivedKey = "notch.archived.ai.sessions"
    private let sessionsFile: String = {
        let dir = NSHomeDirectory() + "/Library/Application Support/Notch"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        return dir + "/ai-sessions.json"
    }()

    private let archivedFile: String = {
        NSHomeDirectory() + "/Library/Application Support/Notch/archived-sessions.json"
    }()

    init() {
        if let saved = UserDefaults.standard.stringArray(forKey: archivedKey) {
            archivedIDs = Set(saved)
        }
        // 加载归档会话（用于"显示已归档"）。
        if let data = try? Data(contentsOf: URL(fileURLWithPath: archivedFile)),
           let saved = try? JSONDecoder().decode([AISession].self, from: data) {
            archivedSessions = saved
        }
        // 恢复已持久化的会话（排除归档的），重启后仍能看到所有会话。
        if let data = try? Data(contentsOf: URL(fileURLWithPath: sessionsFile)),
           let saved = try? JSONDecoder().decode([AISession].self, from: data) {
            sessions = saved.filter { !archivedIDs.contains($0.id) }
        }
    }

    private func persistArchived() {
        guard let data = try? JSONEncoder().encode(archivedSessions) else { return }
        try? data.write(to: URL(fileURLWithPath: archivedFile), options: .atomic)
    }

    private func persistSessions() {
        guard let data = try? JSONEncoder().encode(sessions) else { return }
        try? data.write(to: URL(fileURLWithPath: sessionsFile), options: .atomic)
    }

    /// 会话总数（Vibe 逻辑：所有存在的会话都算，与是否正在执行无关）。
    var activeCount: Int { sessions.count }

    /// 有效状态：活跃状态超 10 分钟无活动视为 done（Stop 事件丢失时的兜底；stats 心跳会刷新活跃会话）。
    func effectiveStatus(_ s: AISession) -> AISession.Status {
        if s.status.isActive, Date().timeIntervalSince(s.updatedAt) > 600 { return .done }
        return s.status
    }

    /// 归档会话：从列表移除并记住 id，防止后续 hook 事件重建；用户再次发言会自动恢复。
    func archive(_ id: String) {
        if let session = sessions.first(where: { $0.id == id }) {
            archivedSessions.append(session)
        }
        archivedIDs.insert(id)
        UserDefaults.standard.set(Array(archivedIDs), forKey: archivedKey)
        remove(id)
    }

    /// 取消归档（用户再次发言时调用）。
    func unarchive(_ id: String) {
        guard archivedIDs.contains(id) else { return }
        archivedIDs.remove(id)
        archivedSessions.removeAll { $0.id == id }
        UserDefaults.standard.set(Array(archivedIDs), forKey: archivedKey)
    }

    func handle(_ event: HookEvent) async -> String {
        // 归档会话：除真实用户消息外一律忽略（用户再次发言会自动恢复）。
        if archivedIDs.contains(event.sessionID) {
            if event.event == "UserMessage" {
                unarchive(event.sessionID)
            } else {
                return "{}"
            }
        }
        switch event.event {
        case "SessionSnapshot":
            // 插件启动快照：只在会话不存在时创建，不覆盖已有会话的实时状态。
            if !sessions.contains(where: { $0.id == event.sessionID }) {
                upsert(event, status: .idle, action: "会话恢复")
            }
        case "SessionStart", "SessionResume":
            upsert(event, status: .idle, action: "会话开始")
        case "UserPromptSubmit":
            let prompt = event.prompt ?? ""
            let preview = prompt.count > 40 ? String(prompt.prefix(40)) + "…" : prompt
            upsert(event, status: .thinking, action: preview.isEmpty ? "思考中" : preview)
        case "UserMessage":
            // 用户真实输入：单独存，不被后续 tool/call 的动作覆盖。
            // 二次过滤系统注入（时间采样行 / system-reminder），防止误显示。
            let raw = event.prompt ?? ""
            let isSystem = raw.hasPrefix("Time sampled while preparing turn")
                || raw.hasPrefix("Browser time zone for this request")
                || raw.hasPrefix("<system-reminder>")
            if isSystem { break }
            if let index = sessions.firstIndex(where: { $0.id == event.sessionID }) {
                var s = sessions[index]
                s.lastUserMessage = raw
                applyDetail(&s, event: event)
                s.status = .thinking
                s.updatedAt = Date()
                sessions[index] = s
            } else {
                upsert(event, status: .thinking, action: "思考中")
            }
        case "PreToolUse", "PermissionRequest", "dshApproval":
            // 自动模式/跳过权限、以及 Claude 的 hook 审批：直接放行（对齐 Vibe --approve-for-me）。
            if event.source == "claude" || approvalMode != .manual {
                return allowDirective(source: event.source, event: event.event)
            }
            let desc = toolDescription(event)
            upsert(event, status: .waitingApproval, action: desc)
            let approval = PendingApproval(
                id: event.toolUseID ?? UUID().uuidString,
                sessionID: event.sessionID,
                tool: event.tool ?? "工具",
                description: desc,
                cwd: event.cwd ?? ""
            )
            pendingApprovals.append(approval)
            ApprovalNotifier.notify(tool: event.tool ?? "工具", detail: desc)
            return await waitDecision(approval.id, source: event.source, event: event.event)
        case "dshQuestion":
            let questions = Self.parseQuestions(event.questionsJSON)
            guard let first = questions.first else { return "{}" }
            let q = PendingQuestion(
                id: first.id, sessionID: event.sessionID, callId: event.callId,
                question: first.question, detail: first.detail, header: first.header,
                options: first.options, multiSelect: first.multiSelect
            )
            // 去重：同一会话同一问题文本只保留一个卡片（DSH 可能对同一问题发多次 request）。
            pendingQuestions.removeAll { $0.sessionID == q.sessionID && $0.question == q.question }
            pendingQuestions.append(q)
            upsert(event, status: .question, action: "提问：\(first.question)")
            ApprovalNotifier.notify(tool: "DSH 提问", detail: first.question)
            let mark = await waitRawDecision(q.id)   // 只等标记，不经过 directive() 转换
            // mark 形如 __ANSWER__:{"answers":[...]} 或 __ALLOW__/__DENY__
            return questionDirective(mark: mark, questions: questions)
        case "dshQuestionSettled":
            // 问题在别处（Vibe / DSH 本体 / 本面板）已结算：清除卡片并释放等待。
            // 插件可能发 question id 或 callId，两者都匹配。
            guard let ids = event.settledIDs, !ids.isEmpty else { return "{}" }
            let matched = pendingQuestions.filter { q in
                ids.contains(q.id) || (q.callId.map { ids.contains($0) } ?? false)
            }
            for q in matched {
                if let cont = decisions.removeValue(forKey: q.id) {
                    cont.resume(returning: "__ANSWER__:{\"answers\":[]}")
                }
                pendingQuestions.removeAll { $0.id == q.id }
            }
            return "{}"
        case "dshQuestionActive":
            // 插件轮询上报仍活跃的问题 id（question id + callId）：清掉已不在活跃集的卡片。
            // 这是 onChanged 失效时的兜底，确保 Vibe 回答后 Notch 及时同步。
            guard let active = event.settledIDs else { return "{}" }  // 复用 settledIDs 字段承载 activeIds
            let stale = pendingQuestions.filter { q in
                let ids = [q.id, q.callId ?? ""].filter { !$0.isEmpty }
                return !ids.contains { active.contains($0) }
            }
            for q in stale {
                if let cont = decisions.removeValue(forKey: q.id) {
                    cont.resume(returning: "__ANSWER__:{\"answers\":[]}")
                }
                pendingQuestions.removeAll { $0.id == q.id }
            }
            return "{}"
        case "dshStats":
            // 统计上报作为活动心跳：更新 stats + updatedAt，但不碰状态（状态由 turn/start/end 控制）。
            if let index = sessions.firstIndex(where: { $0.id == event.sessionID }) {
                var s = sessions[index]
                if let stats = event.statsJSON { s.stats = stats }
                applyDetail(&s, event: event)
                s.updatedAt = Date()
                sessions[index] = s
            }
        case "PostToolUse", "PostToolUseFailure":
            // 工具调用：状态设为 runningTool + 中文动作；但 turn 已结束(done)时不回退。
            if let index = sessions.firstIndex(where: { $0.id == event.sessionID }) {
                var s = sessions[index]
                let activity = Self.toolActivity(event.tool ?? "工具")
                if s.status != .done && s.status != .interrupted {
                    s.status = .runningTool
                    s.updatedAt = Date()
                }
                s.activity = activity
                s.lastAction = activity
                applyDetail(&s, event: event)
                sessions[index] = s
            }
        case "Stop", "AfterAgent":
            upsert(event, status: .done, action: "已结束")
            if let i = sessions.firstIndex(where: { $0.id == event.sessionID }) {
                sessions[i].activity = nil
                sessions[i].needsAttention = false
            }
        case "StopFailure":
            upsert(event, status: .interrupted, action: "已中断")
            if let i = sessions.firstIndex(where: { $0.id == event.sessionID }) { sessions[i].needsAttention = true }
        case "SessionEnd":
            remove(event.sessionID)
        case "Notification":
            // DSH assistant/message：只更新最近回复摘要，不碰状态。
            // 状态由 turn/start(running) / turn/end(done) 精确控制，AI 回复本身不代表"正在运行"。
            if let index = sessions.firstIndex(where: { $0.id == event.sessionID }) {
                var s = sessions[index]
                s.lastReply = event.message
                applyDetail(&s, event: event)
                sessions[index] = s
            } else {
                upsert(event, status: .idle, action: event.message ?? "回复")
            }
        case "dshSessionInfo":
            // 插件上报的细粒度会话信息：子 Agent / 后台任务 / 压缩 / 需要注意。
            if let index = sessions.firstIndex(where: { $0.id == event.sessionID }) {
                var s = sessions[index]
                applyDetail(&s, event: event)
                // 压缩状态显式切换（compact 开始/结束）。
                if event.compacting {
                    s.status = .compacting
                } else if s.status == .compacting {
                    s.status = .thinking
                }
                s.updatedAt = Date()
                sessions[index] = s
            }
        case "SessionTitle":
            // 标题可能在会话建立之前到达，用 upsert 保证不丢。
            upsert(event, status: sessions.first(where: { $0.id == event.sessionID })?.status ?? .idle,
                   action: sessions.first(where: { $0.id == event.sessionID })?.lastAction ?? "会话开始")
        default:
            break
        }
        return allowDirective(source: event.source, event: event.event)
    }

    func decide(_ id: String, allow: Bool) {
        guard let cont = decisions.removeValue(forKey: id) else { return }
        pendingApprovals.removeAll { $0.id == id }
        // 具体 directive 在 waitDecision 里按 source/event 生成，这里只传标记。
        cont.resume(returning: allow ? "__ALLOW__" : "__DENY__")
    }

    /// 回答 DSH 提问：selected 为选中的选项标签，custom 为自定义输入。
    func answer(_ id: String, selected: [String], custom: String? = nil) {
        // 先移除卡片（即使 continuation 已不在，也要清掉 UI）。
        let answered = pendingQuestions.first { $0.id == id }
        pendingQuestions.removeAll { $0.id == id }
        if let q = answered {
            // 同一问题的重复卡片一并清掉。
            pendingQuestions.removeAll { $0.sessionID == q.sessionID && $0.question == q.question }
        }
        guard let cont = decisions.removeValue(forKey: id) else { return }
        var item: [String: Any] = ["id": id, "selected": selected]
        if let custom, !custom.isEmpty { item["custom"] = custom }
        let json = (try? JSONSerialization.data(withJSONObject: ["answers": [item]]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        cont.resume(returning: "__ANSWER__:" + json)
    }

    func remove(_ sessionID: String) {
        sessions.removeAll { $0.id == sessionID }
        pendingApprovals.removeAll { $0.sessionID == sessionID }
        pendingQuestions.removeAll { $0.sessionID == sessionID }
    }

    private func upsert(_ event: HookEvent, status: AISession.Status, action: String) {
        let id = event.sessionID
        let project = (event.cwd as NSString?)?.lastPathComponent ?? "未知项目"
        let tool = event.source
        if let index = sessions.firstIndex(where: { $0.id == id }) {
            var s = sessions[index]
            s.status = status
            s.lastAction = action
            s.updatedAt = Date()
            if let tty = event.terminalTTY { s.tty = tty }
            if let app = event.terminalApp { s.terminalApp = app }
            if let model = event.model { s.model = model }
            if let stats = event.statsJSON { s.stats = stats }
            applyDetail(&s, event: event)
            sessions[index] = s
        } else {
            var s = AISession(
                id: id, tool: tool, project: project, cwd: event.cwd ?? "",
                status: status, lastAction: action, updatedAt: Date(),
                tty: event.terminalTTY, terminalApp: event.terminalApp, model: event.model,
                stats: event.statsJSON
            )
            applyDetail(&s, event: event)
            sessions.append(s)
        }
        sessions.sort { $0.updatedAt > $1.updatedAt }
    }

    /// 工具名 → 中文动作（对齐 Vibe Island 的 Reading/Searching/Editing…）。
    static func toolActivity(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("subagent") || n.contains("task") || n.contains("agent") { return "子任务中" }
        if n.contains("skill") { return "运行技能" }
        if n.contains("read") || n.contains("cat") { return "读取中" }
        if n.contains("grep") || n.contains("glob") || n.contains("search") || n.contains("find") { return "搜索中" }
        if n.contains("write") || n.contains("edit") || n.contains("patch") { return "编辑中" }
        if n.contains("fetch") || n.contains("web") { return "获取中" }
        if n.contains("bash") || n.contains("shell") || n.contains("exec") { return "运行中" }
        if n.contains("think") { return "思考中" }
        return "执行工具"
    }

    /// 把标题/模型/推理强度补进会话（Vibe Island 风格的详细信息）。
    private func applyDetail(_ s: inout AISession, event: HookEvent) {
        if let t = event.title, !t.isEmpty { s.title = t }
        if let m = event.model, !m.isEmpty { s.model = m }
        if let r = event.reasoningEffort, !r.isEmpty { s.reasoningEffort = r }
        if let tools = event.toolsJSON { s.toolsJSON = tools }
        if event.toolCount > 0 { s.toolCount = event.toolCount }
        if event.subagents > 0 { s.subagents = event.subagents }
        if let sa = event.subagentInfoJSON { s.subagentInfo = sa }
        if let bt = event.backgroundTasksJSON { s.backgroundTasks = bt }
        if event.needsAttention { s.needsAttention = true }
    }

    private func toolDescription(_ event: HookEvent) -> String {
        let tool = event.tool ?? "工具"
        let input = event.toolInput ?? ""
        let preview = input.count > 50 ? String(input.prefix(50)) + "…" : input
        return preview.isEmpty ? "\(tool) 请求审批" : "\(tool): \(preview)"
    }

    /// 只等待并返回原始标记，不做 directive 转换（提问的回答本身就是 JSON）。
    private func waitRawDecision(_ id: String) async -> String {
        await withCheckedContinuation { cont in
            decisions[id] = cont
        }
    }

    private func waitDecision(_ id: String, source: String, event: String) async -> String {
        let mark = await withCheckedContinuation { cont in
            decisions[id] = cont
        }
        return directive(mark: mark, source: source, event: event)
    }

    /// 把 __ANSWER__: 标记转成 DSH 的 {answers:[...]}；超时则回退让宿主自己处理。
    private func questionDirective(mark: String, questions: [ParsedQuestion]) -> String {
        if mark.hasPrefix("__ANSWER__:") {
            return String(mark.dropFirst("__ANSWER__:".count))
        }
        // 超时/失败：给每个问题一个空回答，插件侧据此回退 next()
        let empties = questions.map { ["id": $0.id, "selected": [String]()] as [String: Any] }
        let json = (try? JSONSerialization.data(withJSONObject: ["answers": empties]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return json
    }

    /// 解析插件传来的 questions JSON（AskUserQuestionItem[]）。
    static func parseQuestions(_ raw: String?) -> [ParsedQuestion] {
        guard let raw, let data = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { q in
            guard let id = q["id"] as? String, let question = q["question"] as? String else { return nil }
            let options: [QuestionOption] = (q["options"] as? [[String: Any]] ?? []).compactMap { o in
                guard let label = o["label"] as? String else { return nil }
                return QuestionOption(label: label, detail: o["description"] as? String)
            }
            return ParsedQuestion(
                id: id, question: question, detail: q["detail"] as? String,
                header: q["header"] as? String, options: options,
                multiSelect: (q["multiSelect"] as? Bool) ?? false
            )
        }
    }

    private func directive(mark: String, source: String, event: String) -> String {
        let allow = mark == "__ALLOW__"
        // DSH 审批：回传 outcome，插件据此 resolve 拦截的 Promise。
        if source == "dsh" && event == "dshApproval" {
            return "{\"outcome\":\"\(allow ? "allow" : "deny")\"}"
        }
        if source == "claude" {
            let decision = allow ? "allow" : "deny"
            return """
            {"continue":true,"suppressOutput":true,"hookSpecificOutput":{"hookEventName":"\(event)","permissionDecision":"\(decision)","permissionDecisionReason":"\(allow ? "Notch 已允许" : "Notch 已拒绝")"}}
            """
        }
        // codex / gemini 等：PermissionRequest 用 behavior 结构，其余直接放行。
        if event == "PermissionRequest" {
            let behavior = allow ? "allow" : "deny"
            return """
            {"continue":true,"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"\(behavior)"\(allow ? "" : ",\"message\":\"Notch 已拒绝\"")}}}
            """
        }
        return "{}"
    }

    private func allowDirective(source: String, event: String) -> String {
        // 只有阻塞类事件才返回 directive，其余一律 {}，避免被 agent 当成指令。
        guard event == "PreToolUse" || event == "PermissionRequest" || event == "dshApproval" else { return "{}" }
        return directive(mark: "__ALLOW__", source: source, event: event)
    }
}

struct HookEvent {
    var event: String = ""
    var source: String = "claude"
    var sessionID: String = ""
    var cwd: String?
    var prompt: String?
    var message: String?
    var tool: String?
    var toolUseID: String?
    var callId: String?
    var toolInput: String?
    var terminalTTY: String?
    var terminalApp: String?
    var model: String?
    var title: String?
    var reasoningEffort: String?
    var toolsJSON: String?
    var toolCount: Int = 0
    var subagents: Int = 0
    var statsJSON: String?
    var questionsJSON: String?
    var settledIDs: [String]?
    var subagentInfoJSON: String?
    var backgroundTasksJSON: String?
    var compacting: Bool = false
    var needsAttention: Bool = false

    static func parse(_ data: Data) -> HookEvent? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var e = HookEvent()
        e.event = obj["hook_event_name"] as? String ?? ""
        let originator = obj["__notch_source"] as? String
        e.source = originator ?? inferSource(obj)
        e.sessionID = obj["session_id"] as? String ?? obj["thread_id"] as? String ?? UUID().uuidString
        e.cwd = obj["cwd"] as? String
        e.prompt = obj["prompt"] as? String
        e.message = obj["message"] as? String ?? obj["last_assistant_message"] as? String
        e.tool = obj["tool_name"] as? String
        e.toolUseID = obj["tool_use_id"] as? String
        e.callId = obj["callId"] as? String
        e.terminalTTY = obj["terminal_tty"] as? String
        e.terminalApp = obj["terminal_app"] as? String
        e.model = obj["model"] as? String
        e.title = obj["title"] as? String
        e.reasoningEffort = obj["reasoningEffort"] as? String
        e.toolCount = (obj["toolCount"] as? Int) ?? 0
        e.subagents = (obj["subagents"] as? Int) ?? 0
        if let tools = obj["tools"],
           let tdata = try? JSONSerialization.data(withJSONObject: tools) {
            e.toolsJSON = String(data: tdata, encoding: .utf8)
        }
        if let questions = obj["questions"],
           let qdata = try? JSONSerialization.data(withJSONObject: questions) {
            e.questionsJSON = String(data: qdata, encoding: .utf8)
        }
        if let stats = obj["stats"],
           let sdata = try? JSONSerialization.data(withJSONObject: stats) {
            e.statsJSON = String(data: sdata, encoding: .utf8)
        }
        if let ids = obj["settledIds"] as? [String] { e.settledIDs = ids }
        else if let ids = obj["activeIds"] as? [String] { e.settledIDs = ids }
        if let sa = obj["subagentInfo"], let d = try? JSONSerialization.data(withJSONObject: sa) {
            e.subagentInfoJSON = String(data: d, encoding: .utf8)
        }
        if let bt = obj["backgroundTasks"], let d = try? JSONSerialization.data(withJSONObject: bt) {
            e.backgroundTasksJSON = String(data: d, encoding: .utf8)
        }
        e.compacting = (obj["compacting"] as? Bool) ?? false
        e.needsAttention = (obj["needsAttention"] as? Bool) ?? false
        if let input = obj["tool_input"] {
            if let s = input as? String { e.toolInput = s }
            else if let dict = input as? [String: Any] {
                e.toolInput = dict["command"] as? String ?? dict["description"] as? String
                    ?? (try? String(data: JSONSerialization.data(withJSONObject: dict), encoding: .utf8))
            }
        }
        guard !e.event.isEmpty else { return nil }
        return e
    }

    private static func inferSource(_ obj: [String: Any]) -> String {
        // hook CLI 会注入 __notch_source；这里兜底按字段特征判断。
        if obj["permission_suggestions"] != nil || obj["agent_id"] != nil { return "claude" }
        if obj["turn_id"] != nil { return "codex" }
        return "claude"
    }
}
