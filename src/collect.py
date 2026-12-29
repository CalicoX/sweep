#!/usr/bin/env python3
import json
import os
import subprocess
import sys
import time
from pathlib import Path

previous = None
NVME_LIST_TTL = 30.0
VIRTUAL_IFACE = (
    "lo", "docker", "veth", "br-", "tun", "tap", "virbr", "tailscale",
    "wg", "zt", "meta", "cni", "flannel", "virbr",
)

APP_ICONS = {
    "Chrome": "google-chrome",
    "Chromium": "chromium",
    "Cursor": "cursor",
    "ZCode": "zcode",
    "Grok": "grok-bot",
    "Telegram": "org.telegram.desktop",
    "WeChat": "wechat",
    "Ghostty": "com.mitchellh.ghostty",
    "Clash": "clash-verge",
    "Shell": "org.quickshell",
    "Hermes": "hermes",
    "Discord": "discord",
    "Steam": "steam",
    "Figma": "figma",
    "Obsidian": "obsidian",
    "Firefox": "firefox",
    "Code": "code",
}


def read_text(path):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return ""


def cpu_times():
    cores = []
    total = idle = 0
    for line in read_text("/proc/stat").splitlines():
        if not line.startswith("cpu"):
            break
        parts = line.split()
        if len(parts) < 5:
            continue
        nums = [int(x) for x in parts[1:8]]
        tot = sum(nums)
        idl = nums[3] + (nums[4] if len(nums) > 4 else 0)
        if parts[0] == "cpu":
            total, idle = tot, idl
        else:
            cores.append({"total": tot, "idle": idl})
    return {"total": total, "idle": idle, "cores": cores}


def cpu_percent(now, prev):
    dt = max(1, now["total"] - prev["total"])
    di = max(0, now["idle"] - prev["idle"])
    return max(0.0, min(100.0, (1.0 - di / dt) * 100.0))


def cpu_freq_mhz():
    vals = []
    base = Path("/sys/devices/system/cpu")
    for entry in sorted(base.glob("cpu[0-9]*")):
        for name in ("cpufreq/scaling_cur_freq", "cpufreq/cpuinfo_cur_freq"):
            raw = read_text(entry / name)
            if raw.isdigit():
                vals.append(int(raw) / 1000.0)
                break
    if not vals:
        return None
    return round(sum(vals) / len(vals))


def cpu_temp_c():
    hwmon = Path("/sys/class/hwmon")
    if not hwmon.exists():
        return None
    for d in sorted(hwmon.iterdir()):
        name = read_text(d / "name").lower()
        if name != "k10temp":
            continue
        chosen = None
        for inp in sorted(d.glob("temp*_input")):
            label = read_text(inp.with_name(inp.name.replace("_input", "_label"))).lower()
            try:
                value = int(read_text(inp)) / 1000.0
            except ValueError:
                continue
            if label in ("tctl", "tdie"):
                return round(value, 1)
            if chosen is None:
                chosen = value
        if chosen is not None:
            return round(chosen, 1)
    return None


def cpu_model():
    for line in read_text("/proc/cpuinfo").splitlines():
        if line.startswith("model name"):
            return line.split(":", 1)[1].strip()
    return "CPU"


def mem_pressure():
    raw = read_text("/proc/pressure/memory")
    for line in raw.splitlines():
        if not line.startswith("some "):
            continue
        for part in line.split():
            if part.startswith("avg10="):
                try:
                    value = float(part.split("=", 1)[1])
                except ValueError:
                    return 0.0
                return round(max(0.0, min(100.0, value)), 1)
    return 0.0


def mem_stats():
    info = {}
    for line in read_text("/proc/meminfo").splitlines():
        if ":" not in line:
            continue
        key, rest = line.split(":", 1)
        num = rest.strip().split()[0]
        if num.isdigit():
            info[key] = int(num) * 1024
    total = info.get("MemTotal", 0)
    avail = info.get("MemAvailable", info.get("MemFree", 0))
    used = max(0, total - avail)
    swap_total = info.get("SwapTotal", 0)
    swap_free = info.get("SwapFree", 0)
    swap_used = max(0, swap_total - swap_free)
    percent = (used / total * 100.0) if total else 0.0
    swap_percent = (swap_used / swap_total * 100.0) if swap_total else 0.0
    anon = info.get("AnonPages", 0)
    shmem = info.get("Shmem", 0)
    apps = min(anon, used)
    remain = max(0, used - apps)
    cached = min(shmem, remain)
    wired = max(0, remain - cached)
    return {
        "used": used,
        "total": total,
        "percent": round(percent, 1),
        "swapUsed": swap_used,
        "swapTotal": swap_total,
        "swapPercent": round(swap_percent, 1),
        "apps": apps,
        "cached": cached,
        "wired": wired,
        "pressure": mem_pressure(),
    }


def nvidia_gpu():
    cmd = [
        "nvidia-smi",
        "--query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw,power.limit,clocks.gr,fan.speed",
        "--format=csv,noheader,nounits",
    ]
    try:
        raw = subprocess.check_output(cmd, text=True, timeout=0.8)
    except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
        return None
    line = raw.strip().splitlines()[0] if raw.strip() else ""
    parts = [p.strip() for p in line.split(",")]
    if len(parts) < 5:
        return None

    def num(idx):
        try:
            return float(parts[idx])
        except (IndexError, ValueError):
            return None

    mem_used = num(2)
    mem_total = num(3)
    mem_percent = 0.0
    if mem_used is not None and mem_total:
        mem_percent = mem_used / mem_total * 100.0
    return {
        "name": parts[0] or "GPU",
        "percent": round(num(1) or 0.0, 1),
        "memUsedMiB": round(mem_used) if mem_used is not None else None,
        "memTotalMiB": round(mem_total) if mem_total is not None else None,
        "memPercent": round(mem_percent, 1),
        "tempC": round(num(4), 1) if num(4) is not None else None,
        "powerW": round(num(5), 1) if num(5) is not None else None,
        "powerMaxW": round(num(6), 1) if num(6) is not None else None,
        "clockMhz": round(num(7)) if num(7) is not None else None,
        "fan": round(num(8)) if num(8) is not None else None,
    }


def net_counters():
    best = None
    best_bytes = -1
    for line in read_text("/proc/net/dev").splitlines()[2:]:
        if ":" not in line:
            continue
        name, rest = line.split(":", 1)
        name = name.strip()
        if not name or name == "lo":
            continue
        lower = name.lower()
        if any(lower.startswith(prefix) or prefix in lower for prefix in VIRTUAL_IFACE):
            continue
        parts = rest.split()
        if len(parts) < 10:
            continue
        rx, tx = int(parts[0]), int(parts[8])
        total = rx + tx
        if total > best_bytes:
            best_bytes = total
            best = {"iface": name, "rx": rx, "tx": tx}
    return best


def disk_root():
    st = os.statvfs("/")
    total = st.f_frsize * st.f_blocks
    free = st.f_frsize * st.f_bavail
    used = max(0, total - free)
    percent = (used / total * 100.0) if total else 0.0
    return {
        "mount": "/",
        "used": used,
        "total": total,
        "percent": round(percent, 1),
    }


def root_block_device():
    try:
        root_dev = os.stat("/").st_dev
    except OSError:
        return ""
    for line in read_text("/proc/mounts").splitlines():
        parts = line.split()
        if len(parts) < 2 or parts[1] != "/":
            continue
        dev = parts[0]
        if not dev.startswith("/dev/"):
            continue
        try:
            real = os.path.realpath(dev)
        except OSError:
            real = dev
        name = Path(real).name
        if name.startswith("nvme"):
            idx = name.rfind("p")
            if idx > 0 and name[idx + 1:].isdigit():
                return name[:idx]
            return name
    # Fallback via sysfs major:minor matching
    maj, min_ = os.major(root_dev), os.minor(root_dev)
    sys_dev = Path(f"/sys/dev/block/{maj}:{min_}")
    if sys_dev.exists():
        real = str(sys_dev.resolve())
        for part in reversed(Path(real).parts):
            if part.startswith("nvme") and "n" in part and "p" not in part:
                return part
    return ""


def nvme_diskstats():
    out = {}
    for line in read_text("/proc/diskstats").splitlines():
        parts = line.split()
        if len(parts) < 14:
            continue
        name = parts[2]
        if not name.startswith("nvme") or "p" in name or "n" not in name:
            continue
        try:
            out[name] = {
                "readSectors": int(parts[5]),
                "writeSectors": int(parts[9]),
                "ioMs": int(parts[12]),
            }
        except ValueError:
            continue
    return out


def nvme_list_info(prev, now):
    cached = prev.get("nvmeList") if isinstance(prev, dict) else None
    cached_at = float(prev.get("nvmeListAt") or 0) if isinstance(prev, dict) else 0.0
    if isinstance(cached, dict) and cached and (now - cached_at) < NVME_LIST_TTL:
        return cached, cached_at
    info = {}
    try:
        raw = subprocess.check_output(["nvme", "list", "-o", "json"], text=True, timeout=0.8)
        data = json.loads(raw)
        for dev in data.get("Devices") or []:
            path = str(dev.get("DevicePath") or "")
            name = Path(path).name if path else ""
            if not name:
                continue
            info[name] = {
                "model": str(dev.get("ModelNumber") or "").strip(),
                "firmware": str(dev.get("Firmware") or "").strip(),
                "usedBytes": int(dev.get("UsedBytes") or 0),
                "totalBytes": int(dev.get("PhysicalSize") or 0),
            }
    except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired, json.JSONDecodeError, ValueError):
        if isinstance(cached, dict) and cached:
            return cached, cached_at
    return info, now


def nvme_temp_info(ctrl_dir):
    hwmon_root = ctrl_dir / "hwmon"
    dirs = []
    if hwmon_root.exists():
        dirs.extend(sorted(hwmon_root.glob("hwmon*")))
    else:
        for h in sorted(Path("/sys/class/hwmon").glob("hwmon*")):
            if read_text(h / "name").lower() != "nvme":
                continue
            try:
                if (h / "device").resolve() == ctrl_dir.resolve():
                    dirs.append(h)
            except OSError:
                continue
    for d in dirs:
        raw = read_text(d / "temp1_input")
        if not raw:
            continue
        try:
            temp_c = round(int(raw) / 1000.0, 1)
        except ValueError:
            continue
        max_c = None
        for fname in ("temp1_max", "temp1_crit"):
            mraw = read_text(d / fname)
            if mraw:
                try:
                    val = round(int(mraw) / 1000.0, 1)
                    if 40.0 <= val <= 120.0:
                        max_c = val
                        break
                except ValueError:
                    pass
        return temp_c, max_c
    return None, None


def collect_nvme(now, prev, stats_now):
    nvme_root = Path("/sys/class/nvme")
    if not nvme_root.exists():
        return {"drives": [], "readBps": 0, "writeBps": 0, "busyPercent": 0.0}, {}, 0.0
    list_info, list_at = nvme_list_info(prev, now)
    root_dev = root_block_device()
    prev_stats = prev.get("nvmeStats") if isinstance(prev, dict) else None
    dt = (now - float(prev.get("t") or 0)) if valid_prev(prev, now) else 0.0

    drives = []
    total_read = 0.0
    total_write = 0.0
    max_busy = 0.0

    for ctrl_dir in sorted(nvme_root.glob("nvme[0-9]*")):
        ctrl = ctrl_dir.name
        ns_devs = sorted(p.name for p in ctrl_dir.glob(f"{ctrl}n[0-9]*") if "p" not in p.name)
        dev_name = ns_devs[0] if ns_devs else f"{ctrl}n1"
        meta = list_info.get(dev_name) or {}

        model = meta.get("model") or read_text(ctrl_dir / "model") or ctrl.upper()
        firmware = meta.get("firmware") or read_text(ctrl_dir / "firmware_rev") or ""
        state = read_text(ctrl_dir / "state") or "unknown"
        link_speed = read_text(ctrl_dir / "device/current_link_speed")
        link_width_raw = read_text(ctrl_dir / "device/current_link_width")
        link_width = int(link_width_raw) if link_width_raw.isdigit() else None
        temp_c, temp_max_c = nvme_temp_info(ctrl_dir)

        total_bytes = int(meta.get("totalBytes") or 0)
        used_bytes = int(meta.get("usedBytes") or 0)
        if total_bytes <= 0:
            sectors_raw = read_text(f"/sys/block/{dev_name}/size")
            if sectors_raw.isdigit():
                total_bytes = int(sectors_raw) * 512
        used_pct = round(used_bytes / total_bytes * 100.0, 1) if total_bytes > 0 and used_bytes > 0 else 0.0

        read_bps = 0.0
        write_bps = 0.0
        busy_pct = 0.0
        cur_st = stats_now.get(dev_name)
        old_st = prev_stats.get(dev_name) if isinstance(prev_stats, dict) else None
        if cur_st and old_st and dt > 0:
            d_read = max(0, cur_st["readSectors"] - int(old_st.get("readSectors") or 0))
            d_write = max(0, cur_st["writeSectors"] - int(old_st.get("writeSectors") or 0))
            d_io = max(0, cur_st["ioMs"] - int(old_st.get("ioMs") or 0))
            read_bps = (d_read * 512.0) / dt
            write_bps = (d_write * 512.0) / dt
            busy_pct = max(0.0, min(100.0, (d_io / (dt * 1000.0)) * 100.0))

        total_read += read_bps
        total_write += write_bps
        if busy_pct > max_busy:
            max_busy = busy_pct

        drives.append({
            "ctrl": ctrl,
            "dev": dev_name,
            "model": model,
            "firmware": firmware,
            "state": state,
            "isRoot": dev_name == root_dev,
            "linkSpeed": link_speed,
            "linkWidth": link_width,
            "tempC": temp_c,
            "tempMaxC": temp_max_c,
            "usedBytes": used_bytes,
            "totalBytes": total_bytes,
            "usedPercent": used_pct,
            "readBps": round(read_bps),
            "writeBps": round(write_bps),
            "busyPercent": round(busy_pct, 1),
        })

    return {
        "drives": drives,
        "readBps": round(total_read),
        "writeBps": round(total_write),
        "busyPercent": round(max_busy, 1),
    }, list_info, list_at


def app_name(comm, args):
    blob = (str(comm or "") + " " + str(args or "")).lower()
    if "google/chrome" in blob or comm == "chrome":
        return "Chrome"
    if "cursor" in blob and "vangoah" not in blob:
        return "Cursor"
    if "zcode" in blob:
        return "ZCode"
    if "/.grok/" in blob or comm == "grok" or "/opt/grok" in blob:
        return "Grok"
    if "telegram" in blob:
        return "Telegram"
    if "wechat" in blob:
        return "WeChat"
    if "hermes" in blob:
        return "Hermes"
    if "ghostty" in blob:
        return "Ghostty"
    if "quickshell" in blob:
        return "Shell"
    if "clash" in blob:
        return "Clash"
    if "discord" in blob:
        return "Discord"
    if "firefox" in blob:
        return "Firefox"
    if comm in ("code", "code-oss") or "visual studio code" in blob:
        return "Code"
    if "obsidian" in blob:
        return "Obsidian"
    if "steam" in blob:
        return "Steam"
    if "figma" in blob:
        return "Figma"
    return (comm or "process")[:18]


def proc_cpu_ticks(pid):
    raw = read_text(f"/proc/{pid}/stat")
    close = raw.rfind(")")
    if close < 0:
        return 0
    fields = raw[close + 2:].split()
    if len(fields) < 13:
        return 0
    return int(fields[11]) + int(fields[12])


def proc_rss(pid):
    for line in read_text(f"/proc/{pid}/status").splitlines():
        if line.startswith("VmRSS:"):
            parts = line.split()
            if len(parts) >= 2 and parts[1].isdigit():
                return int(parts[1]) * 1024
    return 0


def nvidia_gpu_apps():
    cmd = [
        "nvidia-smi",
        "--query-compute-apps=pid,process_name,used_gpu_memory",
        "--format=csv,noheader,nounits",
    ]
    out = {}
    try:
        raw = subprocess.check_output(cmd, text=True, timeout=0.8)
    except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
        return out
    for line in raw.splitlines():
        parts = [p.strip() for p in line.split(",")]
        if len(parts) < 3 or not parts[0].isdigit():
            continue
        try:
            out[int(parts[0])] = float(parts[2])
        except ValueError:
            continue
    return out


def collect_apps(prev_procs, cpu_delta, mem_total):
    gpu_mem = nvidia_gpu_apps()
    grouped = {}
    next_procs = {}
    proc_root = Path("/proc")
    self_pid = os.getpid()
    for entry in proc_root.iterdir():
        if not entry.name.isdigit():
            continue
        pid = int(entry.name)
        if pid == self_pid:
            continue
        try:
            comm = read_text(entry / "comm")
            cmdline = (entry / "cmdline").read_bytes().replace(b"\x00", b" ").decode("utf-8", "replace").strip()
        except OSError:
            continue
        if not comm or comm.startswith("collect") or comm.startswith("["):
            continue
        if comm in ("systemd", "systemd-journal", "kthreadd"):
            continue
        name = app_name(comm, cmdline)
        rss = proc_rss(pid)
        ticks = proc_cpu_ticks(pid)
        next_procs[str(pid)] = ticks
        rec = grouped.setdefault(name, {
            "name": name,
            "rss": 0,
            "ticks": 0,
            "gpuMiB": 0.0,
            "count": 0,
            "icon": APP_ICONS.get(name, name.lower()),
        })
        rec["rss"] += rss
        rec["count"] += 1
        prev_ticks = int((prev_procs or {}).get(str(pid), ticks))
        rec["ticks"] += max(0, ticks - prev_ticks)
        if pid in gpu_mem:
            rec["gpuMiB"] += gpu_mem[pid]

    cpu_rows = []
    mem_rows = []
    gpu_rows = []
    app_rows = []
    for rec in grouped.values():
        cpu_pct = (100.0 * rec["ticks"] / cpu_delta) if cpu_delta > 0 else 0.0
        mem_pct = (100.0 * rec["rss"] / mem_total) if mem_total > 0 else 0.0
        row = {
            "name": rec["name"],
            "count": rec["count"],
            "icon": rec["icon"],
            "rss": rec["rss"],
            "percent": round(min(100.0, cpu_pct), 1),
            "memPercent": round(min(100.0, mem_pct), 1),
            "gpuMiB": round(rec["gpuMiB"]),
        }
        if row["percent"] > 0.4:
            cpu_rows.append(row)
        if row["rss"] > 32 * 1024 * 1024:
            mem_rows.append(row)
        if row["gpuMiB"] > 0:
            gpu_rows.append(row)
        if row["rss"] > 24 * 1024 * 1024 or row["percent"] > 0.3:
            app_rows.append(row)
    cpu_rows.sort(key=lambda r: r["percent"], reverse=True)
    mem_rows.sort(key=lambda r: r["rss"], reverse=True)
    gpu_rows.sort(key=lambda r: r["gpuMiB"], reverse=True)
    app_rows.sort(key=lambda r: (r["percent"], r["rss"]), reverse=True)
    return {
        "cpu": cpu_rows[:4],
        "mem": mem_rows[:4],
        "gpu": gpu_rows[:4],
        "apps": app_rows[:6],
    }, next_procs


def valid_prev(prev, now):
    if not prev or not isinstance(prev.get("cpu"), dict):
        return False
    dt = now - float(prev.get("t") or 0)
    return 0.2 <= dt <= 10


def deltas(now, cpu_now, net_now, prev):
    cpu_pct = 0.0
    cores = []
    rx_bps = tx_bps = 0.0
    if not valid_prev(prev, now):
        return cpu_pct, cores, rx_bps, tx_bps
    cpu_pct = cpu_percent(cpu_now, prev["cpu"])
    prev_cores = prev["cpu"].get("cores") or []
    for i, core in enumerate(cpu_now["cores"]):
        if i < len(prev_cores):
            cores.append(round(cpu_percent(core, prev_cores[i]), 1))
        else:
            cores.append(0.0)
    if net_now and isinstance(prev.get("net"), dict) and prev["net"].get("iface") == net_now["iface"]:
        dt = now - float(prev.get("t") or 0)
        rx_bps = max(0.0, (net_now["rx"] - int(prev["net"].get("rx") or 0)) / dt)
        tx_bps = max(0.0, (net_now["tx"] - int(prev["net"].get("tx") or 0)) / dt)
    return cpu_pct, cores, rx_bps, tx_bps


def main():
    now = time.time()
    cpu_now = cpu_times()
    net_now = net_counters()
    nvme_now = nvme_diskstats()
    global previous
    prev = previous
    if not valid_prev(prev, now):
        prev_ticks = {}
        for entry in Path("/proc").iterdir():
            if entry.name.isdigit():
                try:
                    prev_ticks[entry.name] = proc_cpu_ticks(int(entry.name))
                except OSError:
                    pass
        time.sleep(0.25)
        now = time.time()
        prev = {
            "t": now - 0.25,
            "cpu": cpu_now,
            "net": net_now,
            "nvmeStats": nvme_now,
            "procs": prev_ticks,
            "nvmeList": prev.get("nvmeList") if isinstance(prev, dict) else None,
            "nvmeListAt": prev.get("nvmeListAt") if isinstance(prev, dict) else 0.0,
        }
        cpu_now = cpu_times()
        net_now = net_counters()
        nvme_now = nvme_diskstats()
    cpu_pct, cores, rx_bps, tx_bps = deltas(now, cpu_now, net_now, prev)
    iface = net_now["iface"] if net_now else ""
    mem = mem_stats()
    cpu_delta = 0
    if prev and isinstance(prev.get("cpu"), dict):
        cpu_delta = max(1, cpu_now["total"] - int(prev["cpu"].get("total") or 0))
    top, next_procs = collect_apps(prev.get("procs") if prev else {}, cpu_delta, mem["total"])
    nvme, nvme_list, nvme_list_at = collect_nvme(now, prev, nvme_now)
    snapshot = {
        "t": now,
        "cpu": {
            "percent": round(cpu_pct, 1),
            "cores": cores,
            "freqMhz": cpu_freq_mhz(),
            "tempC": cpu_temp_c(),
            "model": cpu_model(),
            "load": [float(x) for x in read_text("/proc/loadavg").split()[:3]] or [0, 0, 0],
        },
        "mem": mem,
        "gpu": nvidia_gpu(),
        "net": {
            "iface": iface,
            "rxBps": round(rx_bps),
            "txBps": round(tx_bps),
        },
        "disk": disk_root(),
        "nvme": nvme,
        "top": top,
    }
    previous = {
        "t": now,
        "cpu": cpu_now,
        "net": net_now,
        "nvmeStats": nvme_now,
        "nvmeList": nvme_list,
        "nvmeListAt": nvme_list_at,
        "procs": next_procs,
    }
    json.dump(snapshot, sys.stdout, separators=(",", ":"))
    sys.stdout.write("\n")


if __name__ == "__main__":
    for request in sys.stdin:
        main()
