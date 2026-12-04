#!/usr/bin/env python3
import os
import pathlib
import subprocess
import tempfile

script = pathlib.Path(__file__).with_name("open-attachment.sh")
with tempfile.TemporaryDirectory() as tmp:
    root = pathlib.Path(tmp)
    bin_dir = root / "bin"
    bin_dir.mkdir()
    result = root / "result"
    for name in ("mpv", "tmux", "ffplay", "open", "xdg-open"):
        command = bin_dir / name
        command.write_text('#!/bin/sh\nprintf "%s\\n" "$0" "$@" > "$RESULT"\n')
        command.chmod(0o755)
    env = dict(os.environ, PATH=f"{bin_dir}:{os.environ['PATH']}", RESULT=str(result))
    env.pop("TMUX", None)

    audio = root / "voice note.oga"
    video = root / "video clip.mp4"
    document = root / "document.txt"
    document.write_text("document")
    subprocess.run(
        [
            "ffmpeg",
            "-v",
            "error",
            "-f",
            "lavfi",
            "-i",
            "sine=duration=0.1",
            "-c:a",
            "libopus",
            str(audio),
        ],
        check=True,
    )
    subprocess.run(
        [
            "ffmpeg",
            "-v",
            "error",
            "-f",
            "lavfi",
            "-i",
            "color=black:size=32x32:duration=0.1",
            "-c:v",
            "libx264",
            "-pix_fmt",
            "yuv420p",
            str(video),
        ],
        check=True,
    )

    def run(path):
        subprocess.run(["sh", str(script), str(path)], env=env, check=True)
        return result.read_text().splitlines()

    args = run(audio)
    assert (
        pathlib.Path(args[0]).name == "mpv"
        and "--no-video" in args
        and args[-1] == str(audio)
    ), args
    args = run(video)
    assert (
        pathlib.Path(args[0]).name == "mpv"
        and "--no-video" not in args
        and args[-1] == str(video)
    ), args
    args = run(document)
    assert pathlib.Path(args[0]).name in ("open", "xdg-open") and args[-1] == str(
        document
    ), args
    env["TMUX"] = "test"
    args = run(audio)
    assert (
        pathlib.Path(args[0]).name == "tmux"
        and "display-popup" in args
        and "mpv" in args
    ), args
    assert args[-1] == str(audio), args
    (bin_dir / "mpv").unlink()
    args = run(audio)
    assert pathlib.Path(args[0]).name == "ffplay" and "-nodisp" in args, args
    args = run(video)
    assert pathlib.Path(args[0]).name == "ffplay" and "-nodisp" not in args, args
print("nchat attachment routing: OK")
