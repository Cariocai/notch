#!/usr/bin/env python3
"""Notch hook bridge：读 stdin 的 hook JSON，经 Unix socket 转发给 Notch，输出 directive。
任何失败都静默退出（fail-open），绝不影响 agent 运行。"""
import json
import os
import socket
import subprocess
import sys

SOCK = os.path.expanduser("~/Library/Application Support/Notch/hooks.sock")
SRC = os.environ.get("NOTCH_SOURCE", "claude")

# 终端进程名 → Notch 识别的 terminal_app 名
TERMINAL_PROCS = {
    "Otty": "Otty", "Terminal": "Apple_Terminal", "iTerm": "iTerm.app",
    "Ghostty": "Ghostty", "WezTerm": "WezTerm", "Alacritty": "Alacritty",
    "kitty": "kitty", "Code": "vscode", "Cursor": "Cursor",
}

def terminal_from_ancestors():
    """TERM_PROGRAM 缺失时，沿父进程链找终端 app（Otty/iTerm 等）。"""
    pid = os.getpid()
    for _ in range(12):
        try:
            out = subprocess.run(["ps", "-o", "comm=", "-p", str(pid)],
                                 capture_output=True, text=True, timeout=1).stdout.strip()
            if not out:
                break
            name = os.path.basename(out)
            for proc, app in TERMINAL_PROCS.items():
                if proc.lower() in name.lower():
                    return app
            pid = int(subprocess.run(["ps", "-o", "ppid=", "-p", str(pid)],
                                     capture_output=True, text=True, timeout=1).stdout.strip())
            if pid <= 1:
                break
        except Exception:
            break
    return ""

try:
    raw = sys.stdin.read()
    if not raw.strip():
        sys.exit(0)
    payload = json.loads(raw)
    payload["__notch_source"] = SRC
    # 采集终端信息，供 Notch「跳回终端」使用。hook 由 agent 在终端里拉起，
    # TERM_PROGRAM/TTY 是终端进程注入的环境变量。
    if not payload.get("terminal_app"):
        tp = os.environ.get("TERM_PROGRAM", "") or terminal_from_ancestors()
        if tp:
            payload["terminal_app"] = tp
    if not payload.get("terminal_tty"):
        tty = os.environ.get("TTY", "")
        if tty:
            payload["terminal_tty"] = tty
    data = (json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8")
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(35 if payload.get("hook_event_name") in ("PreToolUse", "PermissionRequest", "dshApproval") else 2)
    s.connect(SOCK)
    s.sendall(data)
    chunks = []
    while True:
        b = s.recv(65536)
        if not b:
            break
        chunks.append(b)
        if b.endswith(b"\n"):
            break
    s.close()
    resp = b"".join(chunks).decode("utf-8", "replace").strip()
    if resp and resp != "{}":
        sys.stdout.write(resp)
except Exception:
    pass
sys.exit(0)
