"""Offline checks for the tmux quota pill."""

import json
import os
from pathlib import Path
import runpy
import sqlite3
import tempfile
from unittest.mock import patch

pill = runpy.run_path(Path(__file__).resolve().parents[1] / "tmux/.config/tmux/ai-usage.py")["pill"]

with tempfile.TemporaryDirectory() as tmp, patch("subprocess.run") as run:
    os.environ["XDG_CACHE_HOME"] = tmp
    os.environ["OPENCODE_DB"] = tmp + "/opencode.db"
    with sqlite3.connect(os.environ["OPENCODE_DB"]) as db:
        db.executescript("""
            CREATE TABLE session_v2(id, directory, parent_id);
            CREATE TABLE session_message(session_id, type, time_created, data);
            INSERT INTO session_v2 VALUES (1, '/repo', NULL);
            INSERT INTO session_message VALUES
                (1, 'assistant', 1, '{"model":{"providerID":"local"}}');
        """)
    assert not pill("zsh", "/repo", "cyan", "black")
    assert not pill("opencode", "/repo", "cyan", "black")
    run.assert_not_called()
    run.return_value.stdout = json.dumps([{"id": "codex", "windows": [
        {"id": "weekly", "percent": 0}, {"id": "session", "percent": 20}
    ]}])
    assert "󰚩 20% / 0%" in pill("codex", "/repo", "cyan", "black")
    with db:
        db.execute("""INSERT INTO session_message VALUES
            (1, 'assistant', 2, '{"model":{"providerID":"openai"}}')""")
    assert "󰚩 20% / 0%" in pill("opencode", "/repo", "cyan", "black")
    run.assert_called_once()
    run.return_value.stdout = '[{"id":"claude","windows":[{"id":"session","percent":-1}]}]'
    assert not pill("claude", "/repo", "cyan", "black")
