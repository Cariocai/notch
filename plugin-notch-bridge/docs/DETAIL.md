# Notch 会话桥

把当前 DSH 会话的运行状态、用户提交的 prompt 实时转发给 Notch（菜单栏胶囊 + 通知面板）。

转发事件：
- `agent/status`：会话开始/结束（running → 运行中，idle → 已完成）
- `agent/inbox/claimed`：用户提交的新 prompt（取前 200 字）

数据经本地 Unix socket 发到 `~/Library/Application Support/Notch/hooks.sock`。Notch 未运行或 socket 不可用时静默跳过，不影响 agent。
