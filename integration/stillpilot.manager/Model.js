function clamp(value, min, max) {
  var n = Number(value)
  if (!isFinite(n)) n = 0
  return Math.max(min, Math.min(max, n))
}

function parseJson(raw, fallback) {
  try {
    var value = JSON.parse(String(raw || ""))
    if (value === undefined || value === null) return fallback
    return value
  } catch (e) {
    return fallback
  }
}

function emptyTop() {
  return { cpu: [], mem: [], gpu: [], apps: [] }
}

function emptyMem() {
  return {
    used: 0, total: 0, percent: 0,
    swapUsed: 0, swapTotal: 0, swapPercent: 0,
    apps: 0, cached: 0, wired: 0, pressure: 0
  }
}

function emptyNvme() {
  return { drives: [], readBps: 0, writeBps: 0, busyPercent: 0 }
}

function emptySnapshot() {
  return {
    cpu: { percent: 0, cores: [], freqMhz: null, tempC: null, model: "CPU", load: [0, 0, 0] },
    mem: emptyMem(),
    gpu: null,
    net: { iface: "", rxBps: 0, txBps: 0 },
    disk: { mount: "/", used: 0, total: 0, percent: 0 },
    nvme: emptyNvme(),
    top: emptyTop()
  }
}

function parseNvmeDrive(raw) {
  if (!raw || typeof raw !== "object") return null
  var ctrl = String(raw.ctrl || "").trim().slice(0, 16)
  var dev = String(raw.dev || ctrl).trim().slice(0, 20)
  if (!ctrl && !dev) return null
  var tempC = raw.tempC === null || raw.tempC === undefined ? null : Number(raw.tempC)
  if (tempC !== null && !isFinite(tempC)) tempC = null
  var tempMaxC = raw.tempMaxC === null || raw.tempMaxC === undefined ? null : Number(raw.tempMaxC)
  if (tempMaxC !== null && !isFinite(tempMaxC)) tempMaxC = null
  var linkWidth = raw.linkWidth === null || raw.linkWidth === undefined ? null : Math.max(0, Math.round(Number(raw.linkWidth) || 0))
  return {
    ctrl: ctrl || dev,
    dev: dev || ctrl,
    model: String(raw.model || ctrl || "NVMe").trim().slice(0, 48),
    firmware: String(raw.firmware || "").trim().slice(0, 20),
    state: String(raw.state || "unknown").trim().slice(0, 16),
    isRoot: raw.isRoot === true,
    linkSpeed: String(raw.linkSpeed || "").trim().slice(0, 24),
    linkWidth: linkWidth,
    tempC: tempC,
    tempMaxC: tempMaxC,
    usedBytes: Math.max(0, Number(raw.usedBytes) || 0),
    totalBytes: Math.max(0, Number(raw.totalBytes) || 0),
    usedPercent: clamp(raw.usedPercent, 0, 100),
    readBps: Math.max(0, Number(raw.readBps) || 0),
    writeBps: Math.max(0, Number(raw.writeBps) || 0),
    busyPercent: clamp(raw.busyPercent, 0, 100)
  }
}

function parseNvme(raw) {
  if (!raw || typeof raw !== "object") return emptyNvme()
  var list = Array.isArray(raw.drives) ? raw.drives : []
  var drives = []
  for (var i = 0; i < list.length && drives.length < 6; i++) {
    var drive = parseNvmeDrive(list[i])
    if (drive) drives.push(drive)
  }
  return {
    drives: drives,
    readBps: Math.max(0, Number(raw.readBps) || 0),
    writeBps: Math.max(0, Number(raw.writeBps) || 0),
    busyPercent: clamp(raw.busyPercent, 0, 100)
  }
}

function parseTopRow(row) {
  if (!row || typeof row !== "object") return null
  var name = String(row.name || "").trim()
  if (!name) return null
  var icon = String(row.icon || name).trim()
  return {
    name: name.slice(0, 18),
    count: Math.max(1, Math.round(Number(row.count) || 1)),
    icon: icon || name.toLowerCase(),
    rss: Math.max(0, Number(row.rss) || 0),
    percent: clamp(row.percent, 0, 100),
    memPercent: clamp(row.memPercent, 0, 100),
    gpuMiB: Math.max(0, Number(row.gpuMiB) || 0)
  }
}

function parseTop(raw) {
  var data = raw && typeof raw === "object" ? raw : {}
  function list(key, max) {
    var limit = Math.max(1, Number(max) || 4)
    var rows = Array.isArray(data[key]) ? data[key] : []
    var out = []
    for (var i = 0; i < rows.length && out.length < limit; i++) {
      var row = parseTopRow(rows[i])
      if (row) out.push(row)
    }
    return out
  }
  return { cpu: list("cpu", 4), mem: list("mem", 4), gpu: list("gpu", 4), apps: list("apps", 6) }
}

function parseSnapshot(raw) {
  var data = parseJson(raw, null)
  if (!data || typeof data !== "object") return emptySnapshot()
  var cpu = data.cpu && typeof data.cpu === "object" ? data.cpu : {}
  var mem = data.mem && typeof data.mem === "object" ? data.mem : {}
  var net = data.net && typeof data.net === "object" ? data.net : {}
  var disk = data.disk && typeof data.disk === "object" ? data.disk : {}
  var cores = Array.isArray(cpu.cores) ? cpu.cores.map(function(v) { return clamp(v, 0, 100) }) : []
  var gpu = null
  if (data.gpu && typeof data.gpu === "object") {
    gpu = {
      name: String(data.gpu.name || "GPU"),
      percent: clamp(data.gpu.percent, 0, 100),
      memUsedMiB: data.gpu.memUsedMiB,
      memTotalMiB: data.gpu.memTotalMiB,
      memPercent: clamp(data.gpu.memPercent, 0, 100),
      tempC: data.gpu.tempC,
      powerW: data.gpu.powerW,
      powerMaxW: data.gpu.powerMaxW,
      clockMhz: data.gpu.clockMhz,
      fan: data.gpu.fan
    }
  }
  return {
    cpu: {
      percent: clamp(cpu.percent, 0, 100),
      cores: cores,
      freqMhz: cpu.freqMhz,
      tempC: cpu.tempC,
      model: String(cpu.model || "CPU"),
      load: Array.isArray(cpu.load) ? cpu.load : [0, 0, 0]
    },
    mem: {
      used: Math.max(0, Number(mem.used) || 0),
      total: Math.max(0, Number(mem.total) || 0),
      percent: clamp(mem.percent, 0, 100),
      swapUsed: Math.max(0, Number(mem.swapUsed) || 0),
      swapTotal: Math.max(0, Number(mem.swapTotal) || 0),
      swapPercent: clamp(mem.swapPercent, 0, 100),
      apps: Math.max(0, Number(mem.apps) || 0),
      cached: Math.max(0, Number(mem.cached) || 0),
      wired: Math.max(0, Number(mem.wired) || 0),
      pressure: clamp(mem.pressure, 0, 100)
    },
    gpu: gpu,
    net: {
      iface: String(net.iface || ""),
      rxBps: Math.max(0, Number(net.rxBps) || 0),
      txBps: Math.max(0, Number(net.txBps) || 0)
    },
    disk: {
      mount: String(disk.mount || "/"),
      used: Math.max(0, Number(disk.used) || 0),
      total: Math.max(0, Number(disk.total) || 0),
      percent: clamp(disk.percent, 0, 100)
    },
    nvme: parseNvme(data.nvme),
    top: parseTop(data.top)
  }
}

function formatTopCpu(rows) {
  var list = Array.isArray(rows) ? rows : []
  if (!list.length) return "—"
  return list.map(function(row) {
    return row.name + "  " + formatPercent(row.percent)
  }).join("\n")
}

function formatTopMem(rows) {
  var list = Array.isArray(rows) ? rows : []
  if (!list.length) return "—"
  return list.map(function(row) {
    return row.name + "  " + formatBytes(row.rss)
  }).join("\n")
}

function formatTopGpu(rows) {
  var list = Array.isArray(rows) ? rows : []
  if (!list.length) return "—"
  return list.map(function(row) {
    return row.name + "  " + Math.round(row.gpuMiB) + " MiB"
  }).join("\n")
}

function formatHeavyBlock(heavy) {
  var h = heavy && Array.isArray(heavy.cpu) ? heavy : emptyTop()
  function flat(text) {
    return String(text || "—").split("\n").join(" · ")
  }
  return "CPU  " + flat(formatTopCpu(h.cpu)) + "\nMEM  " + flat(formatTopMem(h.mem)) + "\nGPU  " + flat(formatTopGpu(h.gpu))
}

function formatPercent(value) {
  return Math.round(clamp(value, 0, 100)) + "%"
}

function formatCpuPercent(value) {
  return clamp(value, 0, 100).toFixed(1) + "%"
}

function formatProcessTitle(row) {
  var data = row && typeof row === "object" ? row : {}
  var name = String(data.name || "").trim() || "process"
  var count = Math.max(1, Math.round(Number(data.count) || 1))
  return name + " · " + count
}

function memSegments(mem) {
  var data = mem && typeof mem === "object" ? mem : {}
  var total = Math.max(1, Number(data.total) || 1)
  function frac(bytes) {
    return Math.max(0, (Number(bytes) || 0) / total)
  }
  var apps = frac(data.apps)
  var cached = frac(data.cached)
  var wired = frac(data.wired)
  var sum = apps + cached + wired
  if (sum > 1) {
    apps /= sum
    cached /= sum
    wired /= sum
  }
  var out = []
  if (apps > 0.002) out.push({ key: "apps", fraction: apps, color: "#E6C35C" })
  if (cached > 0.002) out.push({ key: "cached", fraction: cached, color: "#5EC8D8" })
  if (wired > 0.002) out.push({ key: "wired", fraction: wired, color: "#D46BB0" })
  return out
}

function pressureColor(value) {
  var n = clamp(value, 0, 100)
  if (n >= 80) return "#E05A5A"
  if (n >= 50) return "#E6C35C"
  return "#6BCB77"
}

function pressureSegments(value) {
  var n = clamp(value, 0, 100) / 100
  if (n < 0.005) return []
  return [{ key: "pressure", fraction: n, color: pressureColor(value) }]
}

function formatBytes(bytes) {
  var n = Number(bytes)
  if (!isFinite(n) || n < 0) n = 0
  var units = ["B", "KB", "MB", "GB", "TB"]
  var i = 0
  while (n >= 1024 && i < units.length - 1) {
    n /= 1024
    i++
  }
  var digits = n >= 10 || i === 0 ? 0 : 1
  return n.toFixed(digits) + " " + units[i]
}

function formatRate(bps) {
  return formatBytes(bps) + "/s"
}

function formatMhz(value) {
  var n = Number(value)
  if (!isFinite(n) || n <= 0) return "—"
  if (n >= 1000) return (n / 1000).toFixed(2) + " GHz"
  return Math.round(n) + " MHz"
}

function formatTemp(value) {
  var n = Number(value)
  if (!isFinite(n)) return "—"
  return Math.round(n) + "°"
}

function formatLoad(load) {
  var list = Array.isArray(load) ? load : []
  return list.slice(0, 3).map(function(v) {
    var n = Number(v)
    if (!isFinite(n)) n = 0
    return n.toFixed(2)
  }).join("  ")
}

function isHot(value) {
  return Number(value) >= 85
}

function formatBarValue(value, fallback) {
  if (value === null || value === undefined || value === "") return fallback || "--"
  var n = Math.round(clamp(value, 0, 100))
  return n < 10 ? " " + n : String(n)
}

function barCells(snapshot) {
  var data = snapshot || emptySnapshot()
  return [
    { icon: "󰘚", value: formatBarValue(data.cpu.percent), hot: isHot(data.cpu.percent) },
    { icon: "󰍛", value: formatBarValue(data.mem.percent), hot: isHot(data.mem.percent) },
    { icon: "󰢮", value: data.gpu ? formatBarValue(data.gpu.percent) : "--", hot: !!(data.gpu && isHot(data.gpu.percent)) }
  ]
}

function barLabel(snapshot, vertical) {
  var cells = barCells(snapshot)
  if (vertical) return cells.map(function(cell) { return cell.value.trim() }).join("\n")
  return cells.map(function(cell) { return cell.icon + " " + cell.value }).join("  ")
}

function formatPcieLink(speed, width) {
  var s = String(speed || "")
  var gen = ""
  if (s.indexOf("64.0") >= 0) gen = "Gen6"
  else if (s.indexOf("32.0") >= 0) gen = "Gen5"
  else if (s.indexOf("16.0") >= 0) gen = "Gen4"
  else if (s.indexOf("8.0") >= 0) gen = "Gen3"
  else if (s.indexOf("5.0") >= 0) gen = "Gen2"
  else if (s.indexOf("2.5") >= 0) gen = "Gen1"
  var w = Number(width)
  if (gen && isFinite(w) && w > 0) return gen + " x" + Math.round(w)
  if (gen) return gen
  if (isFinite(w) && w > 0) return "x" + Math.round(w)
  return ""
}

function shortNvmeModel(model) {
  var s = String(model || "").replace(/\s+/g, " ").trim()
  if (!s) return "NVMe"
  if (s.indexOf("MZVLB") >= 0) return "Samsung PM981"
  if (s.indexOf("MZVL2") >= 0) return "Samsung PM9A1"
  if (s.length > 22) return s.slice(0, 21) + "…"
  return s
}

function isNvmeTempHot(tempC, maxC) {
  var t = Number(tempC)
  if (!isFinite(t)) return false
  var m = Number(maxC)
  if (isFinite(m) && m >= 50) return t >= Math.min(70, m - 10)
  return t >= 68
}

function nvmeActivityScore(nvme) {
  if (!nvme || typeof nvme !== "object") return 0
  var busy = clamp(nvme.busyPercent, 0, 100)
  var totalBps = Math.max(0, (Number(nvme.readBps) || 0) + (Number(nvme.writeBps) || 0))
  var throughputScore = 0
  if (totalBps > 0) {
    // Logarithmic visual curve: 100 KB/s -> ~12%, 10 MB/s -> ~48%, 500 MB/s -> ~90%, 2 GB/s -> 100%
    throughputScore = clamp((Math.log(totalBps / 1024 + 1) / Math.log(2 * 1024 * 1024)) * 100, 0, 100)
  }
  return Math.round(Math.max(busy, throughputScore))
}

function tooltip(snapshot) {
  var data = snapshot || emptySnapshot()
  var parts = [
    "CPU " + formatPercent(data.cpu.percent),
    "MEM " + formatPercent(data.mem.percent)
  ]
  if (data.gpu) parts.push("GPU " + formatPercent(data.gpu.percent))
  if (data.nvme && Array.isArray(data.nvme.drives) && data.nvme.drives.length > 0) {
    var hottest = null
    for (var i = 0; i < data.nvme.drives.length; i++) {
      var t = data.nvme.drives[i].tempC
      if (t !== null && t !== undefined && isFinite(Number(t))) {
        if (hottest === null || Number(t) > hottest) hottest = Number(t)
      }
    }
    if (hottest !== null) parts.push("NVMe " + formatTemp(hottest))
  }
  return parts.join(" · ")
}

function pushHistory(values, next, max) {
  var list = Array.isArray(values) ? values.slice() : []
  var cap = Math.max(2, Number(max) || 40)
  list.push(clamp(next, 0, 100))
  if (list.length > cap) list = list.slice(list.length - cap)
  return list
}

function usageTone(value) {
  var n = Number(value)
  if (n >= 90) return "critical"
  if (n >= 75) return "warn"
  return "ok"
}

if (typeof module !== "undefined") {
  module.exports = {
    clamp: clamp,
    parseJson: parseJson,
    emptySnapshot: emptySnapshot,
    emptyTop: emptyTop,
    emptyMem: emptyMem,
    emptyNvme: emptyNvme,
    parseTop: parseTop,
    parseNvme: parseNvme,
    parseSnapshot: parseSnapshot,
    formatTopCpu: formatTopCpu,
    formatTopMem: formatTopMem,
    formatTopGpu: formatTopGpu,
    formatHeavyBlock: formatHeavyBlock,
    formatPercent: formatPercent,
    formatCpuPercent: formatCpuPercent,
    formatProcessTitle: formatProcessTitle,
    memSegments: memSegments,
    pressureColor: pressureColor,
    pressureSegments: pressureSegments,
    formatBytes: formatBytes,
    formatRate: formatRate,
    formatMhz: formatMhz,
    formatTemp: formatTemp,
    formatLoad: formatLoad,
    formatPcieLink: formatPcieLink,
    shortNvmeModel: shortNvmeModel,
    isNvmeTempHot: isNvmeTempHot,
    nvmeActivityScore: nvmeActivityScore,
    isHot: isHot,
    formatBarValue: formatBarValue,
    barCells: barCells,
    barLabel: barLabel,
    tooltip: tooltip,
    pushHistory: pushHistory,
    usageTone: usageTone
  }
}
