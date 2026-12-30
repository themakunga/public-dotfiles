"""Check the system pill with fixed macOS and Linux counters."""

from pathlib import Path
import runpy
from unittest.mock import patch

metrics = runpy.run_path(Path(__file__).resolve().parents[1] / "tmux/.config/tmux/system-usage.py")
render = metrics["render"]
assert render("", 20, 65, 1024, 2097152, 40) == "󰻠 20% 󰍛 65% 󰇚 1.0K/s 󰕒 2.0M/s 󰋊 40 IOPS"
assert metrics["rate"](-1) == "0B/s"

for columns in (60, 80, 120, 195, 255):
    width = columns // 3 - 2
    for graphics in ("", "󰢮 25%"):
        text = render("󰂁 79%", 33, 81, 21504, 5500000, 1538, graphics, width)
        assert len(text) + 2 == columns // 3
        assert "󰻠" in text and "󰍛" in text and ("󰢮" in text) == bool(graphics)
        assert ("󰇚" in text) == ("󰕒" in text)
        if columns >= 120:
            assert "󰋊" in text

gpu = metrics["gpu"]
with patch("sys.platform", "darwin"), patch("subprocess.check_output") as counters:
    counters.return_value = '"Tiler Utilization %"=90,"Device Utilization %"=31'
    assert render("", 20, 65, 1024, 2097152, 40, gpu()) == "󰻠 20% 󰍛 65% 󰢮 31% 󰇚 1.0K/s 󰕒 2.0M/s 󰋊 40 IOPS"
    counters.return_value = '"Device Utilization %"=0'
    assert gpu() == ""
    counters.side_effect = OSError
    assert gpu() == ""

with patch("sys.platform", "linux"), patch.object(Path, "glob") as cards, patch("shutil.which") as nvidia:
    cards.return_value = []
    nvidia.return_value = None
    assert gpu() == ""
    cards.return_value = [Path("gpu_busy_percent")]
    with patch.object(Path, "read_text", return_value="12\n"):
        assert gpu() == "󰢮 12%"
        nvidia.return_value = "nvidia-smi"
        with patch("subprocess.check_output", return_value="N/A\n54\n0"):
            assert gpu() == "󰢮 54%"

samples = [
    "en0 1500 <Link#1> addr 0 0 100 0 0 80 0",
    "1 999 1 2 999 2 10 10 80 1 2 3\n1 12 1 2 30 2 10 15 75 1 2 3",
    "en0 1500 <Link#1> addr 0 0 120 0 0 90 0",
    "page size of 4096 bytes\nAnonymous pages: 3.\nPages wired down: 2.\nPages occupied by compressor: 1.",
    "40960",
]
with patch("subprocess.check_output", side_effect=samples), patch("time.monotonic", side_effect=[1, 2]):
    assert metrics["mac_sample"]() == (25, 60, 20, 10, 42)

files = [
    "cpu 10 0 10 80 0 0 0 0", "a\nb\neth0: 10 0 0 0 0 0 0 0 20", "8 0 sda 10 0 0 0 10",
    "cpu 25 0 20 155 0 0 0 0", "a\nb\neth0: 30 0 0 0 0 0 0 0 30", "8 0 sda 50 0 0 0 12\n8 1 sda1 60 0 0 0 10",
    "MemTotal: 1000 kB\nMemAvailable: 400 kB",
]
with patch.object(Path, "read_text", side_effect=files), patch("time.sleep"), patch("time.monotonic", side_effect=[1, 2]):
    assert metrics["linux_sample"]() == (25, 60, 20, 10, 42)
