"""Readings for the system widgets, from /proc and /sys. None means "this computer does not say"."""
import glob
import os
import platform
import shutil
import time


def _read(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return None


def parse_cpu(stat):
    """(busy, total) ticks from /proc/stat."""
    for line in (stat or "").split("\n"):
        if line.startswith("cpu "):
            n = [int(x) for x in line.split()[1:9] if x.isdigit()]     # guest time is already inside user time
            if len(n) < 4:
                return None
            return sum(n) - n[3] - (n[4] if len(n) > 4 else 0), sum(n)
    return None


def parse_mem(meminfo):
    """(used, total) bytes from /proc/meminfo."""
    v = {}
    for line in (meminfo or "").split("\n"):
        k, _, rest = line.partition(":")
        if rest.split():
            v[k] = int(rest.split()[0]) * 1024
    if "MemTotal" not in v:
        return None
    free = v.get("MemAvailable", v.get("MemFree", 0) + v.get("Cached", 0) + v.get("Buffers", 0))
    return v["MemTotal"] - free, v["MemTotal"]


def parse_net(dev, skip=("lo", "docker", "veth", "br-", "virbr", "tun", "tap", "wg")):
    """(received, sent) bytes from /proc/net/dev, without virtual adapters that would count twice."""
    rx = tx = 0
    for line in (dev or "").split("\n")[2:]:
        name, _, rest = line.partition(":")
        f = rest.split()
        if len(f) >= 9 and not name.strip().startswith(skip):
            rx, tx = rx + int(f[0]), tx + int(f[8])
    return rx, tx


def battery(root="/sys/class/power_supply"):
    """(percent, charging or full) or None when there is no battery."""
    for d in sorted(glob.glob(root + "/*")):
        # A mouse's or headset's battery says scope Device; only the computer's own counts.
        if (_read(d + "/type") or "").strip() == "Battery" and (_read(d + "/scope") or "").strip() != "Device":
            cap = (_read(d + "/capacity") or "").strip()
            if cap.isdigit():
                return min(100, int(cap)), (_read(d + "/status") or "").strip() in ("Charging", "Full", "Not charging")
    return None


def distro(text=None):
    for line in (text if text is not None else _read("/etc/os-release") or "").split("\n"):
        if line.startswith("PRETTY_NAME="):
            return line.split("=", 1)[1].strip().strip("\"'")
    return platform.system()


def size(n):
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or unit == "TB":
            return "%.0f %s" % (n, unit) if n >= 10 or unit == "B" else "%.1f %s" % (n, unit)
        n /= 1024


class Readings:
    """Sampled about once a second, and only for what the shown widgets need."""

    def __init__(self, home=None):
        self.home = home or os.path.expanduser("~")
        self.v, self.history = {}, {"Cpu": [], "Net": []}
        self._cpu = self._net = None

    def sample(self, kinds):
        v = self.v
        if "Cpu" in kinds:
            c = parse_cpu(_read("/proc/stat"))
            if c and self._cpu and c[1] > self._cpu[1]:
                v["cpu"] = min(1, max(0, (c[0] - self._cpu[0]) / (c[1] - self._cpu[1])))
                self._keep("Cpu", v["cpu"])
            self._cpu = c
        if "Memory" in kinds:
            v["mem"] = parse_mem(_read("/proc/meminfo"))
        if "Disk" in kinds:
            try:
                d = shutil.disk_usage(self.home)
                v["disk"] = (d.used, d.used + d.free)
            except OSError:
                v["disk"] = None
        if "Battery" in kinds:
            v["battery"] = battery()
        if "Network" in kinds:
            now, text = time.monotonic(), _read("/proc/net/dev")
            n = parse_net(text) if text else None
            if n and self._net and now > self._net[1]:
                dt = now - self._net[1]
                v["net"] = tuple(max(0, a - b) / dt for a, b in zip(n, self._net[0]))
                self._keep("Net", v["net"][0])
            self._net = (n, now) if n else None
        if "Uptime" in kinds or "ThisPC" in kinds:
            up = _read("/proc/uptime")
            v["uptime"] = float(up.split()[0]) if up else None
        if "ThisPC" in kinds and "pc" not in v:
            mem = parse_mem(_read("/proc/meminfo"))
            v["pc"] = [distro(), "Linux " + platform.release(), "%d processor threads" % (os.cpu_count() or 1)]
            if mem:
                v["pc"].append("%s memory" % size(mem[1]))

    def _keep(self, k, x):
        self.history[k] = (self.history[k] + [x])[-60:]
