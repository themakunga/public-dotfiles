#!/usr/bin/env python3
import fcntl
import os
from pathlib import Path
import signal
import shutil
import subprocess
import sys
import tempfile
import time

if len(sys.argv) > 1 and sys.argv[1] == '--play':
    text = sys.stdin.buffer.read()
    time.sleep(0.5)
    command = [sys.argv[2]]
    if sys.argv[3] != 'say':
        command.append('--stdin')
    subprocess.run(command, input=b'Mensaje de: ' + text, check=True)
    time.sleep(0.5)
else:
    text = Path(sys.argv[1]).read_bytes()
    path = Path(tempfile.gettempdir()) / f'nchat-speech-{os.getuid()}.lock'
    fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        try:
            pid = int(os.read(fd, 32))
            os.killpg(pid, signal.SIGTERM)
        except (ValueError, ProcessLookupError):
            pass
    else:
        names = ('say',) if sys.platform == 'darwin' else ('espeak-ng', 'espeak')
        engine = next(((name, shutil.which(name)) for name in names if shutil.which(name)), None)
        if engine is None:
            notice = 'No supported text-to-speech engine found. Install espeak-ng.' if sys.platform != 'darwin' else 'No supported text-to-speech engine found. Restore macOS say.'
            notifier = shutil.which('osascript' if sys.platform == 'darwin' else 'notify-send')
            if notifier:
                args = [notifier, '-e', 'display notification "' + notice + '" with title "nchat"'] if sys.platform == 'darwin' else [notifier, 'nchat', notice]
                subprocess.run(args, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            else:
                print('\033]9;nchat: ' + notice + '\007', flush=True)
            sys.exit(1)
        message = tempfile.TemporaryFile()
        message.write(text)
        message.seek(0)
        process = subprocess.Popen(
            [sys.executable, __file__, '--play', engine[1], engine[0]], stdin=message,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            start_new_session=True, pass_fds=(fd,),
        )
        os.ftruncate(fd, 0)
        os.write(fd, str(process.pid).encode())
        message.close()
    finally:
        os.close(fd)
