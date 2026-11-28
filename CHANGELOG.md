# 更新日志

## 1.1.0 (build 2) — 2026-11-28

### AI 会话实时接入
- 新增 hook 链路（Unix socket），Claude / Codex / Qoder / WorkBuddy / CodeBuddy 会话状态实时上报
- 会话状态展示：运行中 / 待审批 / 已完成，胶囊待审批时变橙色感叹号
- 审批：PreToolUse / PermissionRequest 弹允许/拒绝，系统通知横幅提醒
- 跳回终端：按 TTY 定位 iTerm / Terminal 的具体 tab
- 全局快捷键 ⌥⇧A 打开面板

### 通知功能
- 通知改按真实 app 图标+名称分组，点行展开，右侧跳转按钮
- FSEvents 监听通知库 WAL，新通知实时刷新 + 胶囊高亮
- 面板搜索过滤、全部已读（UUID 持久化）、单条已读
- 通知中心 AX 跳转，失败回退启动应用

### 设置与体验
- 设置界面重构为系统设置风格分组卡片
- 运行状态诊断页：辅助功能 / 完全磁盘访问 / hook / agent hook / Widget 通道实时状态
- FDA 授权引导（5 步说明 + 一键打开正确设置位置）
- 免打扰时段（跨午夜）、胶囊动效开关
- Widget 显示 AI 会话状态 / 待审批数

### 工程
- 版本集中管理（VERSION 文件 + bump-version.sh，联动 Info.plist / 构建设置）
- 本更新日志随 App 打包，设置内可查看

## 1.0 (build 1) — 初始版本
- 菜单栏胶囊：微信 / AI 会话 / 钉钉三路未读角标
- 左键分区域跳转、右键菜单
- WidgetKit 桌面组件
- 复制系统通知数据库读取未读数（需完全磁盘访问）
