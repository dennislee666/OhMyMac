import AppKit
import IOKit
import Metal

func gpuLoad() -> Double? {
  var iterator: io_iterator_t = 0
  guard
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
      == KERN_SUCCESS
  else { return nil }
  defer { IOObjectRelease(iterator) }
  var peak: Double?
  while true {
    let service = IOIteratorNext(iterator)
    if service == 0 { break }
    defer { IOObjectRelease(service) }
    if let stats = IORegistryEntryCreateCFProperty(
      service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
      as? [String: Any],
      let value = validLoad((stats["Device Utilization %"] as? NSNumber)?.doubleValue)
        ?? validLoad((stats["GPU Activity(%)"] as? NSNumber)?.doubleValue)
    {
      peak = max(value, peak ?? 0)
    }
  }
  return peak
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
private let nsPerCPUTick: Double = {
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
        gpu: row.gpu > 0 ? change(\.gpu) : nil,
        allowed: row.uid == getuid() && row.pid > 1 && row.pid != getpid())
    }
  }
}

struct Frame {
  let sample: Sample
  let live, archive: [Series]
  let tasks: [TaskRow]
  let warning: String
  init(_ points: [Sample], tasks: [TaskRow] = [], failed: Bool = false) {
    let last = points.last ?? Sample(date: Date(), values: [])
    sample = last
    let short = Array(
      points.suffix(40).filter { last.date.timeIntervalSince($0.date) <= 60 && $0.legacy != true })
    live = (0..<3).map { Series(short, index: $0, now: last.date, duration: 60) }
    archive = (0..<3).map { Series(points, index: $0, now: last.date, duration: 36000) }
    self.tasks = tasks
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
  let history: History
  @Published private(set) var seconds = Preferences.interval(
    UserDefaults.standard.integer(forKey: Preferences.intervalKey))
  var timer: Timer?
  var visible = true
  var onSample: ((Sample) -> Void)?
  var previewAlert: (() -> Void)?
  private var busy = false
  private var lastDate: Date?
  private let persist: Bool
  init(persist: Bool = true, run: Bool = true) {
    self.persist = persist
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
    let cadence = seconds
    let limit = Double(cadence) + 2.5
    queue.async { [self] in
      let date = Date()
      let elapsed = date.timeIntervalSince(lastDate ?? .distantPast)
      lastDate = date
      let reset = elapsed <= 0 || elapsed > limit
      let cpu = cpuLoad()
      let ram = usedMemory()
      let point = Sample(
        date: date,
        values: [
          reset ? nil : cpu, gpuLoad(),
          ram > physical ? nil : 100 * Double(ram) / Double(physical),
        ], cadence: cadence)
      history.append(point)
      let list = includeTasks ? reader.tasks(reset: reset, limit: limit) : []
      let snapshot = includeTasks ? Frame(history.points, tasks: list, failed: history.failed) : nil
      DispatchQueue.main.async { [self] in
        onSample?(point)
        if let snapshot { frame = snapshot }
        busy = false
      }
    }
  }
}
