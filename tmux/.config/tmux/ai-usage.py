"""Render the active agent's five-hour and weekly usage for tmux."""

import fcntl
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import time


def provider(command, directory):
    if command != "opencode":
        return command
    data = Path(os.getenv("XDG_DATA_HOME", Path.home() / ".local/share"))
    db = Path(os.getenv("OPENCODE_DB", data / "opencode/opencode.db"))
    # shortcut: use the latest reply per directory until OpenCode exposes pane IDs.
    with sqlite3.connect(db.as_uri() + "?mode=ro", uri=True, timeout=0.2) as conn:
        row = conn.execute("""
            SELECT json_extract(m.data, '$.model.providerID')
            FROM session_message m JOIN session_v2 s ON s.id = m.session_id
            WHERE s.directory = ? AND s.parent_id IS NULL AND m.type = 'assistant'
            ORDER BY m.time_created DESC LIMIT 1
        """, (directory,)).fetchone()
    return row and {"openai": "codex", "anthropic": "claude"}.get(row[0])


def usage(agent):
    # Ask only the active provider. Never open another agent's keychain.
    config = "".join(
        f"providers.{name}.enabled=false\n"
        for name in ("codex", "claude", "opencode", "gemini", "deepseek")
        if name != agent
    )
    result = subprocess.run(
        ["agent-overseer", "-json", "-config", "/dev/stdin"],
        input=config, text=True, capture_output=True, check=True, timeout=12,
    )
    for report in json.loads(result.stdout):
        if report["id"] == agent:
            windows = {w["id"]: w["percent"] for w in report["windows"]}
            short, week = windows.get("session", -1), windows.get("weekly", -1)
            if 0 <= short <= 100 and 0 <= week <= 100:
                return f"{short:.0f}% / {week:.0f}%"
    return ""


def cached_usage(agent):
    cache = Path(os.getenv("XDG_CACHE_HOME", Path.home() / ".cache")) / "tmux"
    cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (cache / f"{agent}-usage").open("a+") as file:
        fcntl.flock(file, fcntl.LOCK_EX)
        file.seek(0)
        value = file.read()
        if value and time.time() - os.fstat(file.fileno()).st_mtime < 120:
            return value.strip()
        try:
            value = usage(agent)
        except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError):
            value = ""
        file.truncate(0)
        file.write(value + "\n")
        return value


def pill(command, directory, color, bg):
    agent = provider(command, directory)
    if agent not in ("codex", "claude", "gemini"):
        return ""
    value = cached_usage(agent)
    if not value:
        return ""
    edge = f"#[fg={color},bg={bg},nobold]"
    return f"{edge}#[fg={bg},bg={color},bold] 󰚩 {value} {edge} "


if __name__ == "__main__":
    try:
        print(pill(*sys.argv[1:]))
    except (OSError, sqlite3.Error, ValueError):
        print()
