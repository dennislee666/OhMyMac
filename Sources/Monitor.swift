import AppKit
import IOKit
import Metal

struct SwapUsage {
  let used: UInt64
  let total: UInt64

  init?(used: UInt64, total: UInt64) {
    guard used <= total else { return nil }
    self.used = used
    self.total = total
  }

  // macOS can report a valid zero before it allocates any swap files.
  var percentage: Double? { total > 0 ? 100 * Double(used) / Double(total) : nil }

  static func read() -> SwapUsage? {
    var info = xsw_usage()
    var length = MemoryLayout<xsw_usage>.size
    guard sysctlbyname("vm.swapusage", &info, &length, nil, 0) == 0,
      length == MemoryLayout<xsw_usage>.size
    else { return nil }
    return SwapUsage(used: info.xsu_used, total: info.xsu_total)
  }
}

struct CoreReader {
  private var previous = [CoreTicks]()

  static func percent(_ current: CoreTicks, since old: CoreTicks) -> Double? {
    // Mach reports unsigned counters. Subtract at the original width to allow wraparound.
    let busy =
      UInt64(current.user &- old.user) + UInt64(current.system &- old.system)
      + UInt64(current.nice &- old.nice)
    let total = busy + UInt64(current.idle &- old.idle)
    return total == 0 ? nil : 100 * Double(busy) / Double(total)
  }

  mutating func read(reset: Bool = false) -> [Double?] {
    let capacity = ProcessInfo.processInfo.processorCount
    var ticks = Array(repeating: CoreTicks(), count: capacity)
    var count = Int(readCoreTicks(&ticks, Int32(capacity)))
    if count < 0 {
      ticks = Array(repeating: CoreTicks(), count: -count)
      count = max(0, Int(readCoreTicks(&ticks, Int32(-count))))
    }
    ticks.removeLast(ticks.count - count)
    defer { previous = ticks }
    guard !reset, count == previous.count else { return Array(repeating: nil, count: count) }
    return zip(ticks, previous).map { Self.percent($0, since: $1) }
  }
}

struct GPUReading {
  let load: Double?
  let count: Int?
  let cores: [Double?]
  let stages: [Double?]
  let name: String?
  private(set) var allDevicesKnown: Bool
  var idleLoad: Double? { allDevicesKnown ? load : nil }

  init(stats: [String: Any] = [:], count: Int? = nil, name: String? = nil) {
    func level(_ key: String) -> Double? { validLoad((stats[key] as? NSNumber)?.doubleValue) }
    self.name = name
    self.count = count.flatMap { $0 > 0 ? $0 : nil }
    load = level("Device Utilization %") ?? level("GPU Activity(%)")
    allDevicesKnown = load != nil
    stages = [load, level("Renderer Utilization %"), level("Tiler Utilization %")]
    // Only accept a driver-supplied vector with an explicit percent unit and matching width.
    // Renderer and tiler are stages of the same GPU, never independent cores.
    if let array = stats["Core Utilization %"] as? [NSNumber], array.count == self.count {
      cores = array.map { validLoad($0.doubleValue) }
    } else {
      cores = []
    }
  }

  static func read() -> GPUReading {
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS
    else { return GPUReading() }
    defer { IOObjectRelease(iterator) }
    var best: GPUReading?
    var allKnown = true
    while true {
      let service = IOIteratorNext(iterator)
      if service == 0 { break }
      defer { IOObjectRelease(service) }
      func property(_ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
          .takeRetainedValue()
      }
      let stats = property("PerformanceStatistics") as? [String: Any] ?? [:]
      let count =
        (property("gpu-core-count") as? NSNumber)?.intValue
        ?? ((property("GPUConfigurationVariable") as? [String: Any])?["num_cores"] as? NSNumber)?
        .intValue
      let reading = GPUReading(stats: stats, count: count, name: property("model") as? String)
      allKnown = allKnown && reading.load != nil
      if best == nil || (reading.load ?? -1) > (best?.load ?? -1) { best = reading }
    }
    var result = best ?? GPUReading()
    result.allDevicesKnown = best != nil && allKnown
    return result
  }
}

let physical = ProcessInfo.processInfo.physicalMemory
func size(_ bytes: UInt64) -> String {
  bytes == 0
    ? "0 KB" : ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .binary)
}
func percent(_ value: Double?) -> String {
  value.map { $0 > 0 && $0 < 0.05 ? "<0.1%" : String(format: "%.1f%%", $0) } ?? "—"
}
struct MachineCapacity {
  let threads: Int
  let bytes: UInt64
  static let current = MachineCapacity(
    threads: ProcessInfo.processInfo.processorCount, bytes: physical)

  func share(_ row: TaskRow, _ index: Int) -> Double? {
    switch index {
    case 0:
      guard threads > 0, let cpu = row.cpu, cpu.isFinite, cpu >= 0 else { return nil }
      return cpu / Double(threads)
    case 1:
      // TASK_POWER_INFO_V2 gives accumulated time, not a verified share of device capacity.
      return validLoad(row.deviceGPUPercent)
    case 2:
      guard bytes > 0 else { return nil }
      return 100 * Double(row.ram) / Double(bytes)
    default: return nil
    }
  }
  // Visual placeholder only. Keep zero distinct from missing values for sorting.
  static func quietGPU(_ index: Int, _ value: Double?) -> Bool {
    index == 1 && (value == nil || value == 0)
  }
  static func label(_ value: Double) -> String {
    if value > 0 && value < 0.01 { return "<0.01%" }
    if value > 100 { return ">100%" }
    return String(format: "%.2f%%", value)
  }
}
enum ManualQuitPolicy {
  static func eligible(owned: Bool, regular: Bool, bundle: String?, path: String?) -> Bool {
    guard owned, regular, let bundle, !bundle.isEmpty, let path,
      !path.hasPrefix("/System/Library/"), bundle != "com.apple.finder" else { return false }
    // A novice-facing app never terminates system/background tasks via raw signals.
    return true
  }
}
struct TaskRow: Identifiable {
  let pid: Int32
  let born: UInt64
  var id: String { "\(pid)-\(born)" }
  let name: String
  let ram: UInt64
  let cpu, gpu: Double?
  let allowed: Bool
  var deviceGPUPercent: Double? = nil
  func metric(_ index: Int) -> Double? {
    switch index {
    case 0: return cpu
    case 1: return gpu
    default: return Double(ram)
    }
  }
  func precedes(_ b: TaskRow, key: Int, descending: Bool, capacity: MachineCapacity? = nil) -> Bool
  {
    let x = capacity == nil ? metric(key) : capacity?.share(self, key)
    let y = capacity == nil ? b.metric(key) : capacity?.share(b, key)
    if x == y { return pid < b.pid }
    guard let x, let y else { return y == nil }
    return descending ? x > y : x < y
  }
  static func delta(_ a: UInt64, _ b: UInt64, nanoseconds: Double, limit: Double = 5) -> Double? {
    guard nanoseconds > 0, nanoseconds < limit * 1e9, b != .max, b >= a else { return nil }
    return Double(b - a) * 100 / nanoseconds
  }
}
// proc_taskinfo reports CPU time in the kernel's absolute time units.
// Rosetta exposes a virtual 1:1 mach_timebase_info, so use the hardware frequency there.
let nsPerCPUTick: Double = {
  #if arch(x86_64)
    var frequency: UInt64 = 0
    var length = MemoryLayout<UInt64>.size
    if Hardware.number("sysctl.proc_translated") == 1,
      sysctlbyname("hw.tbfrequency", &frequency, &length, nil, 0) == 0, frequency > 0
    {
      return 1e9 / Double(frequency)
    }
  #endif
  var timebase = mach_timebase_info_data_t()
  mach_timebase_info(&timebase)
  return Double(timebase.numer) / Double(timebase.denom)
}()
final class Reader {
  var previous = [Int32: Row]()
  var time = 0.0
  func tasks(reset: Bool = false, limit: Double = 5) -> [TaskRow] {
    if reset { previous.removeAll() }
    var rows = Array(repeating: Row(), count: 8192)
    let n = Int(snapshot(&rows, 8192))
    let now = ProcessInfo.processInfo.systemUptime
    let interval = (now - time) * 1e9
    var next = [Int32: Row]()
    defer {
      previous = next
      time = now
    }
    return rows.prefix(n).map { item in
      var row = item
      next[row.pid] = row
      let old = previous[row.pid]
      func change(_ key: KeyPath<Row, UInt64>) -> Double? {
        guard let old, old.born == item.born else { return nil }
        let a = old[keyPath: key]
        let b = item[keyPath: key]
        return TaskRow.delta(a, b, nanoseconds: interval, limit: limit)
      }
      let name = withUnsafeBytes(of: &row.name) {
        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
      }
      return TaskRow(
        pid: row.pid, born: row.born, name: name, ram: row.ram,
        cpu: change(\.cpu).map { $0 * nsPerCPUTick },
        gpu: nil,
        allowed: row.uid == getuid() && row.pid > 1 && row.pid != getpid())
    }
  }
}

struct Frame {
  let sample: Sample
  let live: [Series]
  let memoryHistory: Series
  let swap: SwapUsage?
  let cpuCores: [Double?]
  let gpu: GPUReading
  let tasks: [TaskRow]
  let disk: DiskFrame
  let warning: String
  init(
    _ points: [Sample], tasks: [TaskRow] = [], failed: Bool = false, cpuCores: [Double?] = [],
    gpu: GPUReading = GPUReading(), swap: SwapUsage? = nil, disk: DiskFrame = .empty
  ) {
    let last = points.last ?? Sample(date: Date(), values: [])
    sample = last
    let short = Array(
      points.suffix(40).filter { last.date.timeIntervalSince($0.date) <= 60 && $0.legacy != true })
    live = (0..<3).map { Series(short, index: $0, now: last.date, duration: 60) }
    memoryHistory = Series(points, index: 2, now: last.date, duration: 36000)
    self.swap = swap
    self.cpuCores = cpuCores
    self.gpu = gpu
    self.tasks = tasks
    self.disk = disk
    warning = failed ? tr("历史读写异常", "History error") : ""
  }
}
final class Monitor: ObservableObject {
  @Published var frame = Frame([])
  var tasks: [TaskRow] { frame.tasks }
  var warning: String { frame.warning }
  let chip = MTLCreateSystemDefaultDevice()?.name ?? "Mac"
  let queue = DispatchQueue(label: "monitor", qos: .utility)
  let reader = Reader()
  let optimizer: Optimizer
  private var coreReader = CoreReader()
  private var sampledVisibleCores = false
  private var diskReader = DiskIOReader()
  let history: History
  @Published private(set) var seconds = Preferences.interval(
    UserDefaults.standard.integer(forKey: Preferences.intervalKey))
  var timer: Timer?
  @Published var visible = true
  var onSample: ((Sample) -> Void)?
  var previewAlert: (() -> Void)?
  private var busy = false
  private var lastDate: Date?
  private let persist: Bool
  init(persist: Bool = true, run: Bool = true) {
    self.persist = persist
    optimizer = Optimizer(observeWorkspace: run)
    history = History(
      URL.applicationSupportDirectory.appending(path: "OhMyMac/history.json"), readOnly: !persist)
    guard run else { return }
    tick()
    schedule()
  }
  func setInterval(_ n: Int) {
    guard (3...10).contains(n), seconds != n else { return }
    seconds = n
    if persist { UserDefaults.standard.set(n, forKey: Preferences.intervalKey) }
    schedule()
  }
  private func schedule() {
    timer?.invalidate()
    let ticker = Timer(timeInterval: Double(seconds), repeats: true) { [weak self] _ in self?.tick()
    }
    ticker.fireDate = Date().addingTimeInterval(Double(seconds))
    RunLoop.main.add(ticker, forMode: .common)
    timer = ticker
  }
  func stop() {
    timer?.invalidate()
    if persist { queue.sync { history.flush() } }
  }
  func tick() {
    guard !busy else { return }
    busy = true
    let includeTasks = visible
    let idleApps = optimizer.capture()
    let measureSwap = optimizer.needsMeasurement
    let cadence = seconds
    let limit = Double(cadence) + 2.5
    queue.async { [self] in
      let date = Date()
      let elapsed = date.timeIntervalSince(lastDate ?? .distantPast)
      lastDate = date
      let reset = elapsed <= 0 || elapsed > limit
      let cpu = cpuLoad()
      let cores = includeTasks ? coreReader.read(reset: reset || !sampledVisibleCores) : []
      sampledVisibleCores = includeTasks
      let gpu = GPUReading.read()
      let ram = usedMemory()
      let point = Sample(
        date: date,
        values: [
          reset ? nil : cpu, gpu.load,
          ram > physical ? nil : 100 * Double(ram) / Double(physical),
        ], cadence: cadence)
      history.append(point)
      let monotonic = ProcessInfo.processInfo.systemUptime
      let idle = idleApps.compactMap { app -> IdleObservation? in
        var raw = IdleProbe()
        guard readIdleProbe(app.pid, &raw) != 0 else { return nil }
        return IdleObservation(app: app, metrics: raw)
      }
      let list = includeTasks ? reader.tasks(reset: reset, limit: limit) : []
      let swap = (includeTasks || measureSwap) ? SwapUsage.read() : nil
      let disk = includeTasks ? diskReader.read(date: date, limit: limit, reset: reset) : DiskFrame.empty
      let snapshot =
        includeTasks
        ? Frame(
          history.points, tasks: list, failed: history.failed, cpuCores: cores, gpu: gpu,
          swap: swap, disk: disk)
        : nil
      DispatchQueue.main.async { [self] in
        optimizer.observe(idle, point: point, swap: swap, gpuForIdle: gpu.idleLoad, monotonic: monotonic,
          reset: reset, cadence: cadence, publishUI: visible || measureSwap)
        onSample?(point)
        if visible, let snapshot { frame = snapshot }
        busy = false
      }
    }
  }
}
