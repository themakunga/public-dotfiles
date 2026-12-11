import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    script = root / 'speak.py'
    script.write_text(Path(__file__).with_name('speak-message.py').read_text().replace('sys.platform', "os.environ['TEST_PLATFORM']"))
    bindir = root / 'bin'
    bindir.mkdir()
    message = root / 'message'
    message.write_text('hello')
    log = root / 'log'
    env = dict(os.environ, TMPDIR=tmp, PATH=str(bindir), LOG=str(log), TEST_PLATFORM='linux')
    def command(name, body):
        p = bindir / name
        p.write_text('#!/bin/sh\n' + body + '\n')
        p.chmod(0o755)
    command('notify-send', 'printf "%s\\n" "$*" >> "$LOG"')
    result = subprocess.run([sys.executable, str(script), str(message)], env=env)
    assert result.returncode == 1 and 'Install espeak-ng' in log.read_text()
    log.unlink()
    command('espeak', 'printf "espeak %s\\n" "$*" >> "$LOG"; cat >> "$LOG"')
    # cat is provided explicitly because PATH is intentionally isolated.
    (bindir / 'cat').symlink_to('/bin/cat')
    subprocess.run([sys.executable, str(script), str(message)], env=env, check=True)
    deadline = time.monotonic() + 3
    while (not log.exists() or 'hello' not in log.read_text()) and time.monotonic() < deadline:
        time.sleep(0.05)
    assert 'espeak --stdin' in log.read_text() and 'Mensaje de: hello' in log.read_text()
    time.sleep(0.7)
    log.unlink()
    command('say', 'printf "say\\n" >> "$LOG"; cat >> "$LOG"')
    env['TEST_PLATFORM'] = 'darwin'
    subprocess.run([sys.executable, str(script), str(message)], env=env, check=True)
    deadline = time.monotonic() + 3
    while (not log.exists() or 'hello' not in log.read_text()) and time.monotonic() < deadline:
        time.sleep(0.05)
    assert 'say\nMensaje de: hello' in log.read_text()
    print('Linux fallback, missing-engine notification, and macOS selection: OK')
