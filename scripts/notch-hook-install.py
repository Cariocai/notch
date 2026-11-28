#!/usr/bin/env python3
"""把 Notch hook 追加到 Claude/Codex/Qoder 配置，保留现有所有 hook。
用法：notch-hook-install.py [--apply]   不带 --apply 时只打印将做的改动。"""
import json
import os
import shutil
import sys

HOME = os.path.expanduser("~")
HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "notch-hook.py")
APPLY = "--apply" in sys.argv

CLAUDE_EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                 "PermissionRequest", "Notification", "Stop", "SessionEnd"]
CODEX_EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                "PermissionRequest", "Stop"]

CMD_CLAUDE = f'NOTCH_SOURCE=claude /usr/bin/python3 {HOOK}'
CMD_CODEX = f'NOTCH_SOURCE=codex /usr/bin/python3 {HOOK}'
CMD_QODER = f'NOTCH_SOURCE=qoder /usr/bin/python3 {HOOK}'
CMD_WORKBUDDY = f'NOTCH_SOURCE=workbuddy /usr/bin/python3 {HOOK}'
CMD_CODEBUDDY = f'NOTCH_SOURCE=codebuddy /usr/bin/python3 {HOOK}'

def mark(command, source):
    return f'NOTCH_SOURCE={source}'

def install_json(path, events, command, source):
    if not os.path.exists(path):
        print(f"[skip] {path} 不存在")
        return
    with open(path) as f:
        cfg = json.load(f)
    hooks = cfg.setdefault("hooks", {})
    changed = False
    for ev in events:
        entries = hooks.setdefault(ev, [])
        if any(mark(h.get("command", ""), source) in h.get("command", "") for e in entries for h in e.get("hooks", [])):
            continue
        timeout = 86400 if ev in ("PreToolUse", "PermissionRequest") else 5
        entries.append({"hooks": [{"type": "command", "command": command, "timeout": timeout}]})
        changed = True
        print(f"[add] {path}: hooks.{ev}")
    if changed and APPLY:
        shutil.copy2(path, path + ".notch-backup")
        with open(path, "w") as f:
            json.dump(cfg, f, ensure_ascii=False, indent=2)
        print(f"[write] {path} (备份 .notch-backup)")

def main():
    print("== 将做的改动（DRY RUN，加 --apply 才真正写入）==" if not APPLY else "== 正在写入 ==")
    install_json(os.path.join(HOME, ".claude/settings.json"), CLAUDE_EVENTS, CMD_CLAUDE, "claude")
    install_json(os.path.join(HOME, ".qoder/settings.json"), CLAUDE_EVENTS, CMD_QODER, "qoder")
    install_json(os.path.join(HOME, ".workbuddy/settings.json"), CLAUDE_EVENTS, CMD_WORKBUDDY, "workbuddy")
    install_json(os.path.join(HOME, ".codebuddy/settings.json"), CLAUDE_EVENTS, CMD_CODEBUDDY, "codebuddy")
    # Codex 用独立的 hooks.json
    codex = os.path.join(HOME, ".codex/hooks.json")
    if os.path.exists(codex):
        with open(codex) as f:
            cfg = json.load(f)
        hooks = cfg.setdefault("hooks", {})
        changed = False
        for ev in CODEX_EVENTS:
            entries = hooks.setdefault(ev, [])
            if any(mark(h.get("command", ""), "codex") in h.get("command", "") for e in entries for h in e.get("hooks", [])):
                continue
            timeout = 86400 if ev in ("PreToolUse", "PermissionRequest") else 5
            entries.append({"hooks": [{"type": "command", "command": CMD_CODEX, "timeout": timeout}]})
            changed = True
            print(f"[add] {codex}: hooks.{ev}")
        if changed and APPLY:
            shutil.copy2(codex, codex + ".notch-backup")
            with open(codex, "w") as f:
                json.dump(cfg, f, ensure_ascii=False, indent=2)
            print(f"[write] {codex} (备份 .notch-backup)")
    else:
        print(f"[skip] {codex} 不存在")
    print("完成" if APPLY else "DRY RUN 结束，未写入任何文件")

if __name__ == "__main__":
    main()
