import net from 'node:net'
import os from 'node:os'
import path from 'node:path'
import fs from 'node:fs'

const SOCK = path.join(os.homedir(), 'Library', 'Application Support', 'Notch', 'hooks.sock')
const DEBUG_LOG = path.join(os.homedir(), 'Library', 'Application Support', 'Notch', 'plugin-debug.log')
function dbg(msg) {
  try { fs.appendFileSync(DEBUG_LOG, `[${new Date().toISOString()}] ${msg}\n`) } catch {}
}

// 向 Notch 发事件。回调用来接收 directive（审批场景）。
function send(sessionID, payload, onResponse) {
  try {
    const socket = net.createConnection(SOCK)
    let buf = ''
    socket.on('connect', () => socket.write(JSON.stringify({ ...payload, session_id: 'dsh-' + sessionID, __notch_source: 'dsh' }) + '\n'))
    socket.on('data', d => {
      buf += d.toString()
      if (buf.includes('\n')) { try { onResponse?.(JSON.parse(buf.split('\n')[0])) } catch {} socket.end() }
    })
    socket.on('error', () => {})
    socket.setTimeout(35000, () => socket.destroy())  // 审批最多等 30 秒
  } catch {
    // fail-open 由调用方处理
  }
}

// 系统注入的内容（不是用户真实输入）：system-reminder、时间采样行、时区提示。
const isSystemInjected = t => /^\s*<system-reminder>/.test(t)
  || /^Time sampled while preparing turn/.test(t)
  || /^Browser time zone for this request/.test(t)
// 从 content block 数组取文本；过滤系统注入，只保留真实用户输入。
const contentText = (content, ignoreSystem = true) => {
  if (typeof content === 'string') return !(ignoreSystem && isSystemInjected(content)) ? content : ''
  if (!Array.isArray(content)) return ''
  return content.map(b => {
    if (b?.type !== 'text') return ''
    const t = String(b.text ?? '')
    if (ignoreSystem && isSystemInjected(t)) return ''
    return t
  }).filter(Boolean).join(' ')
}
// assistant/message 的真实文本在 data.message.content（含 reasoning/tool-call/text block）。
const assistantText = data => contentText(data?.message?.content ?? data?.content, false).slice(0, 140)

// 生成 Vibe Island 风格标题："项目 · 首条用户消息预览"。
function vibeTitle(session) {
  try {
    const project = String(session?.cwd ?? process.cwd()).split('/').filter(Boolean).pop() || '会话'
    let first = ''
    const events = session?.snapshotEvents?.() ?? []
    for (const ev of events) {
      if (ev.type !== 'user/message') continue
      const text = contentText(ev.data?.content)
      if (text) { first = text; break }
    }
    if (!first) return project
    const preview = first.length > 16 ? first.slice(0, 16) + '…' : first
    return project + ' · ' + preview
  } catch { return '' }
}

export function apply(ctx) {
  const disposers = []
  // 每个会话最近的工具调用（用于 Notch 显示工具标签行）。
  const toolCalls = new Map()
  // 标题缓存：sessionTitle.get() 会 fold 全部历史事件，只在 turn/start 读一次并缓存。
  const titleCache = new Map()
  // 正在处理的提问 callId：DSH 可能对同一问题发多次 request，重复的委托给宿主 UI，
  // 避免多个 hook 进程同时等待、其中一个挂到超时。
  const activeQuestionCalls = new Set()
  // 发过 dshQuestion 的会话：轮询时只对它们同步 active question ids。
  const questionSessions = new Set()
  // 会话 → 当前显示的 question id 集合：user/message 到达时清除（回答已进会话）。
  const sessionQuestions = new Map()
  // 子 Agent 名称（按会话累积），用于 Notch 显示 "Running N agents"。
  const subagentNames = new Map()

  // 把所有活跃会话快照发给 Notch：首次 + 每 3 秒重发。
  // Notch 随时可能重启，定期重发保证它能重新拿到全部会话（对齐 Vibe Island）。
  // 用 titleCache/header 的标题，不调 sessionTitle.get() 以免重复 fold 全量事件。
  let sessionsCtx
  if (ctx.inject) {
    disposers.push(ctx.inject(['sessions'], child => {
      sessionsCtx = child
      broadcastSnapshots()
    }))
  }
  function broadcastSnapshots() {
    let list = []
    try { list = sessionsCtx?.sessions?.list?.() ?? [] } catch {}
    for (const s of list) {
      try {
        const title = titleCache.get(s.id) || vibeTitle(s) || ''
        send(s.id, { hook_event_name: 'SessionSnapshot', cwd: s.cwd ?? process.cwd(), title: String(title) })
        // 轮询 active questions：Vibe 回答后即使 onChanged 未触发，也能靠这个清掉 Notch 卡片。
        if (questionSessions.has(String(s.id)) && projectionsCtx?.snapshot) {
          try {
            const snap = projectionsCtx.snapshot(s, ['userQuestions'])
            const uq = snap?.userQuestions
            if (!uq) continue
            const activeIds = (uq.active ?? []).flatMap(q => (q.questions ?? []).map(x => String(x.id ?? ''))).concat(
              (uq.active ?? []).map(q => String(q.callId ?? ''))
            ).filter(Boolean)
            send(String(s.id), { hook_event_name: 'dshQuestionActive', activeIds })
          } catch {}
        }
      } catch {}
    }
  }
  const snapshotTimer = setInterval(broadcastSnapshots, 3000)

  // 清理定时器，避免插件卸载后继续重发。
  disposers.push(() => clearInterval(snapshotTimer))

  // 会话状态：与 Vibe Island 一致，把标题/模型/回复等丰富字段一并转发。
  disposers.push(ctx.on('session/event', (session, event) => {
    const data = event.data ?? {}
    // 取会话标题与模型配置（照 Vibe Island 的 requestHeader().config）
    const header = session?.header ?? session?.meta ?? {}
    let requestConfig
    if (event.type === 'turn/start' || event.type === 'turn/end') {
      try {
        const config = session?.requestHeader?.()?.config
        if (config) requestConfig = { model: config.model, reasoningEffort: config.reasoningEffort }
      } catch {}
    }
    // 标题：Vibe 风格「项目 · 首条用户消息」，turn/start 时算一次缓存复用。
    if (event.type === 'turn/start' && !titleCache.has(session.id)) {
      const t = vibeTitle(session)
      if (t) titleCache.set(session.id, t)
    }
    const extra = {
      cwd: process.cwd(),
      title: String(titleCache.get(session.id) || header.title || header.name || data.title || ''),
      ...(requestConfig ?? {})
    }
    switch (event.type) {
      case 'turn/start':
        send(session.id, { hook_event_name: 'UserPromptSubmit', prompt: '', ...extra })
        break
      case 'user/message':
        dbg(`user/message sid=${session.id} surfaceOp=${event.surfaceOp ?? ''} qids=${Array.from(sessionQuestions.get(session.id) ?? []).join(',')}`)
        if (!event.surfaceOp || event.surfaceOp === 'append') {
          const text = contentText(data.content).slice(0, 200)
          // 用独立事件通知用户消息，避免被后续 tool/call 的动作覆盖。
          if (text) send(session.id, { hook_event_name: 'UserMessage', prompt: text, ...extra })
          // 用户消息进入会话 = 问答已结束（无论答在 Vibe/Notch/本体）：清除 Notch 卡片。
          const qids = sessionQuestions.get(session.id)
          if (qids && qids.size) {
            dbg(`-> send dshQuestionSettled ${Array.from(qids).join(',')}`)
            send(session.id, { hook_event_name: 'dshQuestionSettled', cwd: process.cwd(), settledIds: Array.from(qids), ...extra })
            sessionQuestions.delete(session.id)
          }
        }
        break
      case 'assistant/message': {
        const text = assistantText(data)
        if (text) send(session.id, { hook_event_name: 'Notification', message: text, ...extra })
        break
      }
      case 'session/title': {
        const title = String(data.title ?? data.text ?? '')
        if (title) {
          titleCache.set(session.id, title)
          send(session.id, { hook_event_name: 'SessionTitle', title, ...extra })
        }
        break
      }
      case 'tool/call': {
        const name = String(data.name ?? '工具')
        // 累积该会话最近的工具调用，像 Vibe Island 的工具标签行。
        const list = toolCalls.get(session.id) ?? []
        const last = list[list.length - 1]
        if (last?.name !== name || Date.now() - (last?.at ?? 0) > 500) {
          list.push({ name, at: Date.now() })
          if (list.length > 12) list.shift()
          toolCalls.set(session.id, list)
        }
        const names = list.map(x => x.name).slice(-6)
        const subagents = names.filter(n => /subagent|agent|teammate|spawn/i.test(n)).length
        send(session.id, {
          hook_event_name: 'PostToolUse', tool_name: name,
          tools: names, toolCount: list.length, subagents, ...extra
        })
        // 子 Agent：把名字记下来，连同状态发给 Notch（对齐 Vibe "Running N agents"）。
        if (/subagent|teammate|spawn|task/i.test(name)) {
          const sa = subagentNames.get(session.id) ?? new Map()
          const label = String(data.label ?? data.description ?? name).slice(0, 40)
          sa.set(label, 'running')
          subagentNames.set(session.id, sa)
          const info = Array.from(sa, ([n, st]) => ({ name: n, status: st }))
          send(session.id, { hook_event_name: 'dshSessionInfo', subagentInfo: info, ...extra })
        }
        break
      }
      case 'compaction/start':
        // 上下文压缩开始：通知 Notch 显示"压缩上下文"。
        send(session.id, { hook_event_name: 'dshSessionInfo', compacting: true, ...extra })
        break
      case 'compaction/end':
        // 压缩结束。
        send(session.id, { hook_event_name: 'dshSessionInfo', compacting: false, ...extra })
        break
      case 'turn/end':
        // 子 Agent 全部完成后收尾：标记 done 再发给 Notch。
        if (subagentNames.has(session.id)) {
          const sa = subagentNames.get(session.id)
          for (const k of sa.keys()) sa.set(k, 'done')
          const info = Array.from(sa, ([n, st]) => ({ name: n, status: st }))
          send(session.id, { hook_event_name: 'dshSessionInfo', subagentInfo: info, ...extra })
        }
        send(session.id, { hook_event_name: 'Stop', ...extra })
        toolCalls.delete(session.id)
        break
    }
  }, { global: true }))

  // 审批：waterfall 语义——返回 Promise<ApprovalOutcome> 来 claim，
  // Notch 答复后 resolve('allowed-once'|'rejected')；失败/超时 return next() 委托给宿主 UI。
  // Outcome 是字符串，不是对象（见 docs/subsystems/approval.zh.md）。
  disposers.push(ctx.on('approval/request', (req, next) => {
    const sid = String(req?.agent?.session?.id ?? req?.sessionId ?? 'main')
    const fallback = () => (typeof next === 'function' ? next() : Promise.resolve('unavailable'))
    return new Promise(resolve => {
      let settled = false
      const finish = (v) => { if (!settled) { settled = true; resolve(v) } }

      try {
        send(sid, {
          hook_event_name: 'dshApproval',
          cwd: process.cwd(),
          tool_name: String(req?.toolName ?? 'tool'),
          tool_use_id: String(req?.callId ?? ''),
          prompt: String(req?.displayReason ?? req?.reason ?? '')
        }, reply => {
          // reply 无 outcome（超时/失败）→ 回退宿主，绝不误判为拒绝。
          if (reply?.outcome === 'allow') finish('allowed-once')
          else if (reply?.outcome === 'deny') finish('rejected')
          else finish(fallback())
        })
      } catch {
        finish(fallback())
      }
      // 30 秒超时：回退给宿主 UI，绝不卡住 agent。
      setTimeout(() => { if (!settled) finish(fallback()) }, 32000)
    })
  }, { prepend: true }))

  // DSH 提问：把 questions 转发到 Notch 面板，用户点选项/输入回答后回传。
  // waterfall 语义同审批：失败/超时 return next() 委托给 DSH 自己的 UI。
  disposers.push(ctx.on('user-questions/request', (req, next) => {
    const sid = String(req?.agent?.session?.id ?? req?.sessionId ?? 'main')
    dbg(`user-questions/request sid=${sid} qids=${(req?.questions ?? []).map(q=>q?.id).join(',')} waitCallId=${req?.wait?.callId ?? ''}`)
    const fallback = () => (typeof next === 'function' ? next() : Promise.resolve({ answers: [] }))
    const callId = String(req?.wait?.callId ?? '')
    // 去重：callId 相同（或退化为会话+问题文本签名）的重复 request 直接交还宿主 UI。
    const signature = callId || (sid + '|' + JSON.stringify(req?.questions ?? []).slice(0, 200))
    if (activeQuestionCalls.has(signature)) return fallback()
    activeQuestionCalls.add(signature)
    questionSessions.add(sid)
    // 记录 question id：user/message 到达时据此清除 Notch 卡片。
    for (const q of (req?.questions ?? [])) {
      if (q?.id) {
        let set = sessionQuestions.get(sid) ?? new Set()
        set.add(String(q.id))
        sessionQuestions.set(sid, set)
      }
    }
    return new Promise(resolve => {
      let settled = false
      const finish = (v) => {
        if (settled) return
        settled = true
        activeQuestionCalls.delete(signature)
        resolve(v)
      }
      try {
        send(sid, {
          hook_event_name: 'dshQuestion',
          cwd: process.cwd(),
          callId,
          questions: req?.questions ?? []
        }, reply => {
          dbg(`dshQuestion reply sid=${sid} answers=${JSON.stringify(reply?.answers ?? null)}`)
          const answers = reply?.answers
          if (Array.isArray(answers) && answers.length) finish({ answers })
          else finish(fallback())
        })
      } catch {
        dbg(`dshQuestion send error sid=${sid}`)
        finish(fallback())
      }
      setTimeout(() => { if (!settled) { dbg(`dshQuestion timeout sid=${sid}`); finish(fallback()) } }, 32000)
    })
  }, { prepend: true }))

  // sessionProjections：订阅统计/问答结算 + 定期轮询 active questions。
  let projectionsCtx
  if (ctx.inject) {
    ctx.inject(['sessionProjections'], child => {
      const sp = child.sessionProjections
      projectionsCtx = sp
      if (!sp?.onChanged) return
      disposers.push(sp.onChanged((session, key, value) => {
        const sid = session?.id ?? session?.header?.id
        if (!sid) return
        if (key === 'sessionStats' && value) {
          send(String(sid), {
            hook_event_name: 'dshStats',
            cwd: process.cwd(),
            stats: {
              turns: value.turns ?? 0,
              steps: value.steps ?? 0,
              llmMs: value.llmMs ?? 0,
              toolMs: value.toolMs ?? 0,
              decodeTokens: value.decodeTokens ?? 0
            }
          })
        } else if (key === 'userQuestions' && value) {
          // 问题在任意端（Vibe/DSH 本体/本面板）被回答后进入 settled，
          // 通知 Notch 清掉对应卡片。用 answers[].id（question id）优先，callId 兜底。
          const settledIds = []
          for (const item of (value.settled ?? [])) {
            for (const a of (item.answers ?? [])) {
              if (a?.id) settledIds.push(String(a.id))
            }
            if (item.callId) settledIds.push(String(item.callId))
          }
          if (settledIds.length) {
            send(String(sid), {
              hook_event_name: 'dshQuestionSettled',
              cwd: process.cwd(),
              settledIds
            })
          }
        }
      }))
    })
  }

  return () => disposers.forEach(fn => { try { fn() } catch {} })
}
