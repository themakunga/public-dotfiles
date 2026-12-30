"""Sample native system counters for the left tmux status pill."""

from contextlib import suppress
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time


def output(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.DEVNULL, timeout=4)


def battery():
    if sys.platform == "darwin":
        status = output("pmset", "-g", "batt")
        level = re.search(r"(\d+)%", status)
        if not level:
            return ""
        percent = int(level[1])
        charging = "; charging" in status
    else:
        path = next(Path("/sys/class/power_supply").glob("BAT*/capacity"), None)
        if not path:
            return ""
        percent = int(path.read_text())
        charging = path.with_name("status").read_text().strip() == "Charging"
    icon = "󰂄" if charging else "󰁺󰁻󰁼󰁽󰁾󰁿󰂀󰂁󰂂󰁹"[min(percent // 10, 9)]
    return f"{icon} {percent}%"


def gpu():
    readings = []
    if sys.platform == "darwin":
        with suppress(OSError, subprocess.SubprocessError):
            stats = output("ioreg", "-r", "-c", "IOAccelerator", "-d", "1", "-l")
            readings = re.findall(r'"Device Utilization %"\s*=\s*(\d+)', stats)
    else:
        for path in Path("/sys/class/drm").glob("card[0-9]*/device/gpu_busy_percent"):
            with suppress(OSError):
                readings.append(path.read_text().strip())
        if shutil.which("nvidia-smi"):
            with suppress(OSError, subprocess.SubprocessError):
                readings.extend(output("nvidia-smi", "--query-gpu=utilization.gpu", "--format=csv,noheader,nounits").split())
    usage = max((int(v) for v in readings if v.isdecimal() and int(v) <= 100), default=0)
    return f"󰢮 {usage}%" if usage else ""


def mac_network():
    # Link rows count each physical interface once, excluding VPN and loopback.
    rx = tx = 0
    for row in output("netstat", "-ibn").splitlines():
        fields = row.split()
        if row.startswith("en") and fields[2].startswith("<Link"):
            rx += int(fields[-5])
            tx += int(fields[-2])
    return rx, tx


def mac_sample():
    rx, tx = mac_network()
    start = time.monotonic()
    # The first iostat row averages everything since boot.
    row = output("iostat", "-n", "32", "-c", "2", "-w", "1").splitlines()[-1].split()
    down, up = mac_network()
    elapsed = time.monotonic() - start
    cpu = 100 - float(row[-4])
    iops = sum(float(n) for n in row[:-6][1::3])
    vm = output("vm_stat")
    page_size = int(re.search(r"page size of (\d+)", vm)[1])
    pages = dict(re.findall(r"^([^:\n]+):\s+(\d+)", vm, re.M))
    used = sum(int(pages[k]) for k in ("Anonymous pages", "Pages wired down", "Pages occupied by compressor"))
    memory = 100 * used * page_size / int(output("sysctl", "-n", "hw.memsize"))
    return cpu, memory, (down - rx) / elapsed, (up - tx) / elapsed, iops


def linux_counters():
    ticks = list(map(int, Path("/proc/stat").read_text().splitlines()[0].split()[1:9]))
    rx = tx = ops = 0
    for row in Path("/proc/net/dev").read_text().splitlines()[2:]:
        name, data = row.split(":")
        if name.strip() != "lo":
            rx += int(data.split()[0])
            tx += int(data.split()[8])
    for row in Path("/proc/diskstats").read_text().splitlines():
        fields = row.split()
        if re.fullmatch(r"sd[a-z]+|vd[a-z]+|nvme\d+n\d+|mmcblk\d+|xvd[a-z]+", fields[2]):
            ops += int(fields[3]) + int(fields[7])
    return sum(ticks), ticks[3] + ticks[4], rx, tx, ops


def linux_sample():
    before = linux_counters()
    start = time.monotonic()
    time.sleep(1)
    total, idle, rx, tx, ops = (b - a for a, b in zip(before, linux_counters()))
    elapsed = time.monotonic() - start
    mem = dict(re.findall(r"^(MemTotal|MemAvailable):\s+(\d+)", Path("/proc/meminfo").read_text(), re.M))
    memory = 100 * (1 - int(mem["MemAvailable"]) / int(mem["MemTotal"]))
    return 100 * (1 - idle / total), memory, rx / elapsed, tx / elapsed, ops / elapsed


def rate(value):
    value = max(0, value)
    for unit in ("B", "K", "M", "G"):
        if value < 1024 or unit == "G":
            return f"{value:.0f}{unit}/s" if value >= 10 or unit == "B" else f"{value:.1f}{unit}/s"
        value /= 1024


def render(charge, cpu, memory, down, up, iops, graphics="", width=None):
    parts = [
        charge, f"󰻠 {cpu:.0f}%", f"󰍛 {memory:.0f}%", graphics,
        f"󰇚 {rate(down)}", f"󰕒 {rate(up)}", f"󰋊 {iops:.0f} IOPS",
    ]
    text = " ".join(filter(None, parts))
    if width is None:
        return text
    if len(text) <= width:
        return text.center(width)
    compact = [part.removesuffix(" IOPS").removesuffix("/s").replace(" ", "") for part in parts]
    # Keep both network rates together and prioritize CPU, memory and GPU on narrow clients.
    for fields in (compact, compact[:-1], compact[:4], compact[1:4], compact[1:3], compact[1:2]):
        text = " ".join(filter(None, fields))
        if len(text) <= width:
            return text.center(width)
    return " " * width


if __name__ == "__main__":
    sample = mac_sample if sys.platform == "darwin" else linux_sample
    width = int(sys.argv[1]) if len(sys.argv) > 1 else None
    print(render(battery(), *sample(), graphics=gpu(), width=width))
