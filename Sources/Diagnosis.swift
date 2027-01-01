import Foundation
import Darwin

/// This is the kernel's memory-pressure level, not memory usage or swap size.
/// Unknown values and inaccessible sysctl are never treated as normal.
enum DiagnosisMemoryPressure: Int32, Equatable {
  case normal = 1, warning = 2, critical = 4
  static func read() -> DiagnosisMemoryPressure? {
    var raw: Int32 = 0
    var length = MemoryLayout<Int32>.size
    guard sysctlbyname("kern.memorystatus_vm_pressure_level", &raw, &length, nil, 0) == 0,
      length == MemoryLayout<Int32>.size else { return nil }
    return DiagnosisMemoryPressure(rawValue: raw)
  }
}

struct DiagnosisInputs {
  let pressure: DiagnosisMemoryPressure?
  let startup: VolumeUsage?
  let measuredAt: Date
  static func read() -> DiagnosisInputs {
    DiagnosisInputs(pressure: DiagnosisMemoryPressure.read(), startup: VolumeUsage.read(), measuredAt: Date())
  }
}

enum DiagnosisSeverity: String, Identifiable {
  case normal, attention, high, unknown, information
  var id: String { rawValue }
  var concerns: Bool { self == .attention || self == .high }
}

enum DiagnosisKind: String, Identifiable {
  case cpu, gpu, memory, diskSpace, diskIO, network
  var id: String { rawValue }
  var title: String {
    switch self {
    case .cpu: return "CPU"
    case .gpu: return "GPU"
    case .memory: return tr("内存压力", "Memory pressure")
    case .diskSpace: return tr("启动磁盘空间", "Startup disk space")
    case .diskIO: return tr("磁盘读写", "Disk activity")
    case .network: return tr("网络", "Network")
    }
  }
  var icon: String {
    switch self {
    case .cpu: return "cpu"
    case .gpu: return "display"
    case .memory: return "memorychip"
    case .diskSpace: return "internaldrive"
    case .diskIO: return "arrow.up.arrow.down"
    case .network: return "network"
    }
  }
}

struct DiagnosisFinding: Identifiable {
  let kind: DiagnosisKind
  let severity: DiagnosisSeverity
  let evidence: [String]
  let advice: String
  var id: DiagnosisKind { kind }
  var title: String { kind.title }
}

struct DiagnosisUse {
  let current: Double?
  let peak: Double?
  /// Elapsed span between consecutive sampled values above threshold, not observed between samples.
  let highSampleSpan: TimeInterval?
}

struct DiagnosisProcess: Identifiable {
  let name: String
  let pid: Int32
  let born: UInt64
  let cpuShare: Double?
  let ram: UInt64
  let runningFor: TimeInterval?
  var id: String { "\(pid)-\(born)" }
}

struct DiagnosisReport {
  let checkedAt: Date
  let snapshotAt: Date?
  let findings: [DiagnosisFinding]
  let cpuProcesses: [DiagnosisProcess]
  let memoryProcesses: [DiagnosisProcess]
  var concerns: Int { findings.filter { $0.severity.concerns }.count }
  var unknown: Int { findings.filter { $0.severity == .unknown }.count }
  var summary: String {
    if concerns > 0 { return tr("有 \(concerns) 项值得优先检查", "\(concerns) area(s) worth checking first") }
    if unknown > 0 { return tr("可核实的指标暂未发现明确高压力", "No clear high pressure in the verified readings") }
    return tr("当前采样未显示明确高压力", "Current readings show no clear high pressure")
  }
}

enum DiagnosisAnalyzer {
  static let highLoad = 85.0
  static let highSpan = 15.0
  static func fresh(_ date: Date, now: Date, tolerance: Double) -> Bool {
    let age = now.timeIntervalSince(date)
    return age >= -0.5 && age <= max(tolerance, 5)
  }

  static func utilization(_ samples: [Sample], index: Int, current: Double?, now: Date, threshold: Double = highLoad) -> DiagnosisUse {
    let recent = samples.filter { !$0.values.isEmpty && $0.legacy != true && (0...60).contains(now.timeIntervalSince($0.date)) }
      .sorted { $0.date < $1.date }
    let actual = validLoad(current)
    let peak = recent.compactMap { validLoad($0.values.indices.contains(index) ? $0.values[index] : nil) }.max()
    var highSampleSpan: Double?
    if let actual, actual >= threshold, let last = recent.last,
      validLoad(last.values.indices.contains(index) ? last.values[index] : nil).map({ $0 >= threshold }) == true,
      fresh(last.date, now: now, tolerance: last.tolerance) {
      var end = last
      // One sample alone gives zero seconds of elapsed high-sample evidence.
      highSampleSpan = 0
      for sample in recent.dropLast().reversed() {
        let gap = end.date.timeIntervalSince(sample.date)
        guard gap > 0, gap <= end.tolerance,
          validLoad(sample.values.indices.contains(index) ? sample.values[index] : nil).map({ $0 >= threshold }) == true else { break }
        end = sample
        highSampleSpan = last.date.timeIntervalSince(end.date)
      }
    }
    return DiagnosisUse(current: actual, peak: peak, highSampleSpan: highSampleSpan)
  }

  static func loadEvidence(_ use: DiagnosisUse) -> [String] {
    var evidence: [String] = [
      tr("当前：\(percent(use.current))", "Current: \(percent(use.current))"),
      tr("最近 60 秒有效样本最高：\(percent(use.peak))", "Peak in valid samples, last 60 s: \(percent(use.peak))")
    ]
    if let span = use.highSampleSpan {
      evidence.append(span > 0
        ? tr("相邻高负载样本跨度 \(Int(span)) 秒（均 ≥85%）", "Consecutive high samples span \(Int(span)) s (all ≥85%)")
        : tr("仅单次高负载样本，尚不能确认持续", "One high sample; duration not established"))
    }
    return evidence
  }

  static func loadSeverity(_ use: DiagnosisUse) -> DiagnosisSeverity {
    guard let current = use.current else { return .unknown }
    if current >= highLoad { return (use.highSampleSpan ?? 0) >= highSpan ? .high : .attention }
    return .normal
  }

  static func analyze(frame: Frame, pressure: DiagnosisMemoryPressure?, startup: VolumeUsage?, now: Date = Date()) -> DiagnosisReport {
    let frameIsFresh = fresh(frame.sample.date, now: now, tolerance: frame.sample.tolerance)
      && frame.live.first?.samples.isEmpty == false
    let current = frameIsFresh ? frame.sample.values : [nil, nil, nil]
    let cpu = utilization(frame.live[0].samples, index: 0, current: current[0], now: now)
    let gpu = utilization(frame.live[1].samples, index: 1, current: current[1], now: now)
    var cpuEvidence = loadEvidence(cpu)
    let busyCores = frameIsFresh ? frame.cpuCores.compactMap(validLoad).filter { $0 >= 90 }.count : 0
    if busyCores > 0 {
      cpuEvidence.append(tr("当前有 \(busyCores) 个逻辑核心 ≥90%", "\(busyCores) logical core(s) currently ≥90%"))
    }
    var cpuSeverity = loadSeverity(cpu)
    if cpuSeverity == .normal && busyCores > 0 { cpuSeverity = .attention }
    let cpuAdvice: String
    if cpuSeverity.concerns {
      cpuAdvice = tr("先看下方 CPU 占用靠前的进程；编译、导出等任务可能是正常消耗。完成工作后再手动关闭不需要的程序。", "Review the CPU-heavy processes below. Builds or exports can be legitimate. Save your work before manually closing any unnecessary app.")
    } else if cpuSeverity == .unknown {
      cpuAdvice = tr("等待监控重新采样；当前 CPU 状态未核实。", "Wait for a new monitor sample; current CPU state is not verified.")
    } else { cpuAdvice = tr("当前没有明显整机 CPU 高负载；短时波峰不等于故障。", "No obvious high overall CPU load now. Short peaks are not necessarily problems.") }

    var gpuEvidence = loadEvidence(gpu)
    var gpuSeverity = loadSeverity(gpu)
    if !frame.gpu.allDevicesKnown || !frameIsFresh {
      gpuEvidence.append(tr("部分或全部 GPU 数据无法核实", "Some or all GPU data could not be verified"))
      if gpuSeverity == .normal { gpuSeverity = .unknown }
    }
    let gpuAdvice: String
    if gpuSeverity.concerns {
      gpuAdvice = tr("视频处理、3D 或 AI 任务可能使 GPU 繁忙；先确认这些任务是否仍需要。当前无法据此判定具体进程持续占用。", "Video, 3D or AI work may be using the GPU. Check whether that work is still needed; these readings do not establish a process's sustained GPU use.")
    } else if gpuSeverity == .unknown {
      gpuAdvice = tr("缺少可靠 GPU 读数，不足以判断显卡是否繁忙。", "Reliable GPU readings are missing; GPU activity cannot be established.")
    } else { gpuAdvice = tr("当前可核实的 GPU 负载不高。", "Verified current GPU load is not high.") }

    var memoryEvidence = [tr("当前物理内存使用率：\(percent(current[2]))", "Current RAM usage: \(percent(current[2]))")]
    if frameIsFresh, let swap = frame.swap {
      memoryEvidence.append(tr("交换空间已用：\(size(swap.used))（仅作上下文）", "Swap used: \(size(swap.used)) (context only)"))
    } else {
      memoryEvidence.append(tr("交换空间：未核实", "Swap: not verified"))
    }
    let memorySeverity: DiagnosisSeverity
    let memoryAdvice: String
    switch pressure {
    case .normal:
      memorySeverity = .normal
      memoryEvidence.insert(tr("macOS 内存压力：正常（本次读取）", "macOS memory pressure: normal (this check)"), at: 0)
      memoryAdvice = tr("系统会主动使用缓存和交换空间；内存使用率较高不代表需要清空内存。", "macOS uses caches and swap automatically; high RAM usage alone does not mean memory needs clearing.")
    case .warning:
      memorySeverity = .attention
      memoryEvidence.insert(tr("macOS 内存压力：警告（本次读取）", "macOS memory pressure: warning (this check)"), at: 0)
      memoryAdvice = tr("先保存文档，检查下方占内存较大的进程；手动关闭不用的窗口或应用。不要强行清空交换空间。", "Save documents and review memory-heavy processes below. Manually close unused windows or apps; do not forcibly clear swap.")
    case .critical:
      memorySeverity = .high
      memoryEvidence.insert(tr("macOS 内存压力：严重（本次读取）", "macOS memory pressure: critical (this check)"), at: 0)
      memoryAdvice = tr("优先保存正在编辑的文件，暂停不必要的大任务并正常退出闲置应用。如果仍卡顿，再考虑重启。", "Save active work first, pause unnecessary heavy jobs and quit unused apps normally. If pressure persists, consider a restart.")
    case nil:
      memorySeverity = .unknown
      memoryEvidence.insert(tr("macOS 内存压力：不可读", "macOS memory pressure: unavailable"), at: 0)
      memoryAdvice = tr("不能用交换空间大小替代内存压力判断。本页不会建议强制清理。", "Swap size cannot substitute for memory pressure. This check never recommends force-clearing memory.")
    }

    var spaceEvidence: [String] = []
    let spaceSeverity: DiagnosisSeverity
    let spaceAdvice: String
    if let startup, let used = startup.percentUsed {
      let freePercentage = 100 - used
      spaceEvidence = [tr("启动数据卷可用：\(Hardware.storage(startup.available)) / \(Hardware.storage(startup.capacity))", "Startup Data volume free: \(Hardware.storage(startup.available)) / \(Hardware.storage(startup.capacity))"),
        tr("可用比例：\(percent(freePercentage))，不计 NAS 等网络卷", "Free: \(percent(freePercentage)); excludes NAS/network volumes")]
      if startup.available < 3_000_000_000 {
        spaceSeverity = .high
      } else if startup.available < 10_000_000_000 || (freePercentage < 5 && startup.available < 50_000_000_000) {
        spaceSeverity = .attention
      } else { spaceSeverity = .normal }
      spaceAdvice = spaceSeverity.concerns
        ? tr("启动盘剩余空间较紧，进入磁盘页查看容量归因，确认文件用途与备份后手动整理。诊断不会自动删除文件。", "Startup space is tight. Review storage attribution in Disk and manually tidy files only after checking their purpose and backups. This diagnosis deletes nothing.")
        : tr("本次未触发低剩余空间提示；容量充足并不代表磁盘读写一定正常。", "No low-free-space trigger in this check. That does not prove disk I/O is healthy.")
    } else {
      spaceSeverity = .unknown
      spaceEvidence = [tr("无法获取启动数据卷可用容量", "Startup Data volume free space unavailable")]
      spaceAdvice = tr("请到磁盘页重新读取容量。", "Refresh disk capacity in Disk.")
    }

    let diskPoints = (frame.disk.points[DiskFrame.totalID] ?? []).filter { (0...60).contains(now.timeIntervalSince($0.date)) }
    let liveDisk = diskPoints.last.flatMap { fresh($0.date, now: now, tolerance: frame.sample.tolerance) ? $0.rate : nil }
    let rates = diskPoints.compactMap(\.rate)
    var ioEvidence = [
      tr("本地物理磁盘合计 · 当前读：\(speed(liveDisk?.read)) / 写：\(speed(liveDisk?.write))", "Local physical drive total · current read: \(speed(liveDisk?.read)) / write: \(speed(liveDisk?.write))"),
      tr("最近 60 秒有效样本最高 · 读：\(speed(rates.map(\.read).max())) / 写：\(speed(rates.map(\.write).max()))", "Last 60 s valid-sample peak · read: \(speed(rates.map(\.read).max())) / write: \(speed(rates.map(\.write).max()))")
    ]
    if liveDisk == nil { ioEvidence.append(tr("当前读写采样不可用", "Current I/O sample unavailable")) }
    let findings = [
      DiagnosisFinding(kind: .cpu, severity: cpuSeverity, evidence: cpuEvidence, advice: cpuAdvice),
      DiagnosisFinding(kind: .gpu, severity: gpuSeverity, evidence: gpuEvidence, advice: gpuAdvice),
      DiagnosisFinding(kind: .memory, severity: memorySeverity, evidence: memoryEvidence, advice: memoryAdvice),
      DiagnosisFinding(kind: .diskSpace, severity: spaceSeverity, evidence: spaceEvidence, advice: spaceAdvice),
      DiagnosisFinding(kind: .diskIO, severity: liveDisk == nil ? .unknown : .information, evidence: ioEvidence,
        advice: tr("读写速度不等于磁盘延迟或健康度。若此时正在复制、备份或构建，可等任务结束后再观察。", "Throughput does not establish disk latency or health. If copying, backing up or building, check again when the task ends.")),
      DiagnosisFinding(kind: .network, severity: .unknown,
        evidence: [tr("本次未执行外网连通、延迟或测速检查", "No internet connectivity, latency or speed test in this check")],
        advice: tr("如果只有网页或联网应用卡，请查看网络页的网卡、隧道和实时收发；本次不能判定网络或 VPN 正常。", "If only web pages or online apps are slow, review interfaces, tunnels and traffic on Network. This check cannot establish network or VPN health."))
    ]
    let processes = frameIsFresh ? frame.tasks.map { row -> DiagnosisProcess in
      let started = Date(timeIntervalSince1970: Double(row.born) / 1_000_000)
      let age = frame.sample.date.timeIntervalSince(started)
      let runningFor = row.born > 0 && started.timeIntervalSince1970 >= 946684800 && age >= 0 ? age : nil
      return DiagnosisProcess(name: row.name, pid: row.pid, born: row.born,
        cpuShare: validLoad(MachineCapacity.current.share(row, 0)), ram: row.ram, runningFor: runningFor)
    } : []
    return DiagnosisReport(checkedAt: now, snapshotAt: frameIsFresh ? frame.sample.date : nil, findings: findings,
      cpuProcesses: Array(processes.filter { ($0.cpuShare ?? 0) > 0 }.sorted { ($0.cpuShare ?? 0) > ($1.cpuShare ?? 0) }.prefix(3)),
      memoryProcesses: Array(processes.filter { $0.ram > 0 }.sorted { $0.ram > $1.ram }.prefix(3)))
  }

  private static func speed(_ value: Double?) -> String {
    guard let value, value.isFinite, value >= 0 else { return "— MB/s" }
    return String(format: "%.1f MB/s", value)
  }

  static func elapsed(_ value: TimeInterval?) -> String {
    guard let value, value.isFinite, value >= 0 else { return "—" }
    let minutes = Int(value / 60)
    if minutes < 1 { return tr("不足 1 分钟", "<1 min") }
    if minutes < 60 { return tr("\(minutes) 分钟", "\(minutes) min") }
    let hours = minutes / 60
    if hours < 24 { return tr("\(hours) 小时 \(minutes % 60) 分", "\(hours) h \(minutes % 60) min") }
    return tr("\(hours / 24) 天 \(hours % 24) 小时", "\(hours / 24) d \(hours % 24) h")
  }
}
