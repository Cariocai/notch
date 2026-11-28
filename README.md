# Notch

macOS 菜单栏应用：把通知、AI 会话（DSH / Claude Code / Codex 等）聚合到一个伪刘海屏面板里，并支持在面板内完成工具审批和问答。

## 功能

- **菜单栏胶囊**：通知未读数、AI 会话数、待审批/待回答问题数
- **伪刘海屏面板**：点击胶囊后从屏幕顶部中央展开，横向卡片显示各 AI 会话的标题、模型、用户输入、AI 回复、工具调用、统计信息
- **通知聚合**：读取系统通知数据库，按 App 分组，点击跳转到对应通知
- **工具审批 / 问答**：DSH 的工具审批、`ask_user_question` 可直接在面板内处理
- **会话持久化**：重启后保留会话列表
- **模式切换**：设置里可在「伪刘海屏 / 经典弹窗」之间切换

## 目录结构

| 路径 | 说明 |
|------|------|
| `Sources/NotificationIsland/` | 主 App（SwiftUI + AppKit） |
| `Sources/NotificationIslandWidget/` | WidgetKit 小组件 |
| `plugin-notch-bridge/` | DSH 插件，转发会话事件给 Notch |
| `scripts/notch-hook.py` | Claude Code / Codex 等 hook 桥接脚本 |
| `scripts/notch-hook-install.py` | hook 安装脚本 |
| `scripts/` | 构建 / 安装 / 版本脚本 |

## 构建与安装

```bash
bash scripts/gen_xcodeproj.py          # 生成 Xcode 工程
bash scripts/build-xcode.sh            # 构建
bash scripts/install-xcode.sh          # 安装到 /Applications
```

需要 macOS 14+ 与 Xcode。签名使用本地自签名身份，保持 TCC（辅助功能 / 完全磁盘访问）授权在升级后不失效。

## 接入 AI Agent

- **DSH**：把 `plugin-notch-bridge/` 注册为 DSH 插件（见其 `docs/DETAIL.md`）
- **Claude Code 等**：运行 `scripts/notch-hook-install.py --apply` 安装 hook

## 权限

通知内容读取需要「完全磁盘访问」；跳转通知需要「辅助功能」。设置窗口内有授权引导。
