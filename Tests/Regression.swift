import Foundation
import SQLite3

func regression(_ temp: URL) throws {
  // Real local mount snapshot is an owned value; a synthetic nested mount must be
  // excluded from cleanup even if its path is otherwise a valid fixture directory.
  precondition(LocalMounts.snapshot()?.isEmpty == false)
  let scopeRoot = temp.appending(path: "scope-audit")
  let nested = scopeRoot.appending(path: "nested-mount")
  try fm.createDirectory(at: nested, withIntermediateDirectories: true)
  let regular = scopeRoot.appending(path: "ordinary")
  try Data([1,2,3]).write(to: regular)
  let scope = LocalCleanupScope(root: scopeRoot, fixtureMounts: [nested.path])!
  precondition(scope.contains(regular) && !scope.contains(nested) && !scope.containsTree(scopeRoot))
  precondition(!scope.contains(temp))
  precondition(LocalMounts.alias("/System/Volumes/Data/Users/demo/a") == "/Users/demo/a")
  let command = LocalCommand.run("/usr/bin/printf", ["fixture"], timeout: 2)
  precondition(command?.status == 0 && command?.data == Data("fixture".utf8))
  let commandStarted = ProcessInfo.processInfo.systemUptime
  precondition(LocalCommand.run("/bin/sleep", ["2"], timeout: 0.1) == nil)
  precondition(ProcessInfo.processInfo.systemUptime - commandStarted < 2)
  precondition(LocalCommand.run("/usr/bin/printf", [String(repeating: "x", count: 2048)], timeout: 2, outputLimit: 32) == nil)
  precondition(ManualQuitPolicy.eligible(owned: true, regular: true, bundle: "com.example.app", path: "/Applications/Example.app"))
  precondition(!ManualQuitPolicy.eligible(owned: true, regular: false, bundle: "com.example.background", path: "/Applications/Example.app"))
  precondition(!ManualQuitPolicy.eligible(owned: true, regular: true, bundle: "com.apple.finder", path: "/System/Library/CoreServices/Finder.app"))
  precondition(!ManualQuitPolicy.eligible(owned: false, regular: true, bundle: "com.example.app", path: "/Applications/Example.app"))
  let oversized = temp.appending(path: "oversized-history.json")
  try Data().write(to: oversized)
  let oversizedFile = try FileHandle(forWritingTo: oversized)
  try oversizedFile.truncate(atOffset: 17 * 1024 * 1024)
  try oversizedFile.close()
  let rejectedHistory = History(oversized, readOnly: true)
  precondition(rejectedHistory.failed && rejectedHistory.points.isEmpty)
  print("PASS audit local mount boundary, bounded subprocess output/timeout, manual GUI-only control and oversized history guard")
  let old = Date().addingTimeInterval(-100 * 86400)
  let recent = Date().addingTimeInterval(-10 * 86400)
  let now0 = Date()
  precondition(FileAge.evaluate(used: nil, added: nil, modified: old, created: old, downloads: false, now: now0) == nil)
  precondition(FileAge.evaluate(used: old, added: nil, modified: old, created: old, downloads: false, now: now0)?.basis == .usage)
  precondition(FileAge.evaluate(used: recent, added: old, modified: old, created: old, downloads: true, now: now0) == nil)
  precondition(FileAge.evaluate(used: nil, added: old, modified: old, created: recent, downloads: true, now: now0)?.basis == .added)
  precondition(FileAge.evaluate(used: nil, added: nil, modified: old, created: old, downloads: true, now: now0)?.basis == .modified)
  precondition(FileAge.evaluate(used: old, added: old, modified: recent, created: old, downloads: true, now: now0) == nil)
  precondition(FileAge.decode("usage:132")?.days == 132 && FileAge.decode("unknown:132") == nil)
  let app = IdleApp(pid: 99000, name: "Sample", bundle: "com.apple.textedit", path: "/Applications/Sample.app", activation: 0)
  func observation(_ app: IdleApp = app, born: UInt64 = 10, cpu: UInt64 = 10,
    reads: UInt64 = 10, writes: UInt64 = 10, children: Int32 = 0) -> IdleObservation {
    IdleObservation(app: app, metrics: IdleProbe(born: born, cpu: cpu, ram: 1 << 20, reads: reads, writes: writes, children: children))
  }
  precondition(IdlePolicy.eligible(bundle: app.bundle, regular: true, hidden: true, active: false))
  for b in [nil, "com.apple.Terminal", "com.microsoft.VSCode", "com.google.Chrome", "com.apple.finder", "unknown"] {
    precondition(!IdlePolicy.eligible(bundle: b, regular: true, hidden: true, active: false))
  }
  precondition(!IdlePolicy.eligible(bundle: app.bundle, regular: true, hidden: false, active: false))
  precondition(!IdlePolicy.eligible(bundle: app.bundle, regular: true, hidden: true, active: true))
  precondition(!IdlePolicy.eligible(bundle: app.bundle, regular: false, hidden: true, active: false))
  var evidence: IdleEvidence?
  for t in stride(from: 0, through: 1800, by: 3) {
    evidence = IdleEvidence.next(evidence, observation(), at: Double(t), limit: 5.5, gpu: 1, reset: false)
    precondition(evidence?.ready == (t == 1800))
  }
  let ready = evidence!
  precondition(ready.canQuit(observation(), now: 1801, maxAge: 5.5, gpu: 1))
  precondition(!ready.canQuit(observation(born: 11), now: 1801, maxAge: 5.5, gpu: 1))
  precondition(!ready.canQuit(observation(writes: 12), now: 1801, maxAge: 5.5, gpu: 1))
  precondition(!ready.canQuit(observation(children: 1), now: 1801, maxAge: 5.5, gpu: 1))
  precondition(!ready.canQuit(observation(cpu: 9), now: 1801, maxAge: 5.5, gpu: 1))
  let switched = IdleApp(pid: app.pid, name: app.name, bundle: app.bundle, path: app.path, activation: 1)
  precondition(!ready.canQuit(observation(switched), now: 1801, maxAge: 5.5, gpu: 1))
  precondition(!ready.canQuit(observation(), now: 1810, maxAge: 5.5, gpu: 1))
  precondition(!ready.canQuit(observation(), now: 1801, maxAge: 5.5, gpu: nil))
  precondition(IdleEvidence.next(ready, observation(), at: 1803, limit: 5.5, gpu: 4, reset: false) == nil)
  precondition(IdleEvidence.next(ready, observation(), at: 1810, limit: 5.5, gpu: 1, reset: false)?.ready == false)
  precondition(IdleEvidence.next(ready, observation(), at: 1803, limit: 5.5, gpu: 1, reset: true)?.ready == false)
  let disabled = Optimizer(observeWorkspace: false)
  disabled.preview(ResourceReading(sample: Sample(date: now0, values: [1, 1, 1]), swap: nil), suggestions: [IdleSuggestion(evidence: ready)])
  disabled.apply(appIDs: [ready.observation.id], cacheIDs: [])
  precondition(!disabled.busy && disabled.result == nil)
  let sleeper = Process()
  sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
  sleeper.arguments = ["1"]
  try sleeper.run()
  precondition("sleep".withCString { processPrefixRunning($0) != 0 })
  var probe = IdleProbe()
  let available = readIdleProbe(sleeper.processIdentifier, &probe) != 0
  precondition(!available || (probe.born > 0 && probe.children == 0 && sameProcess(sleeper.processIdentifier, probe.born) != 0))
  sleeper.waitUntilExit()
  print("Live targeted libproc idle counters available:", available)
  print("PASS 90-day evidence, unknown use, 30-minute continuous idle, activation/PID/I/O/children/GPU/gap safeguards and fixture action isolation")
  let a = DiskCounters(identity: 1, read: 1_000_000, write: 3_000_000)
  let b = DiskCounters(identity: 1, read: 3_000_000, write: 9_000_000)
  precondition(DiskRate.between(a, b, elapsed: 2, limit: 5) == DiskRate(read: 1, write: 3))
  precondition(DiskRate.between(a, a, elapsed: 2, limit: 5) == DiskRate(read: 0, write: 0))
  precondition(DiskRate.between(b, a, elapsed: 2, limit: 5) == nil)
  precondition(DiskRate.between(a, b, elapsed: 30, limit: 5) == nil)
  precondition(DiskRate.between(a, DiskCounters(identity: 2, read: 4_000_000, write: 10_000_000), elapsed: 2, limit: 5) == nil)
  precondition(DiskRate.sum([DiskRate(read: 1, write: 2), DiskRate(read: 3, write: 5)]) == DiskRate(read: 4, write: 7))
  precondition(DiskRate.sum([DiskRate(read: 0, write: 0), nil]) == nil)
  precondition(DiskTopology.usage([(10, 3), (20, 4)])?.used == 23)
  precondition(DiskTopology.usage([(10, 11)]) == nil)
  let topology = DiskTopology.read()
  let ids = Set(topology.devices.map(\.id))
  let counters = DiskIOReader.counters(disks: ids)
  print("Live physical disks", topology.devices.map { ($0.id, $0.rawSize ?? 0, $0.usage?.capacity ?? 0) }, "IO driver counters", counters, "network", topology.network.map(\.name))
  precondition(!ids.isEmpty && !counters.isEmpty)
  var diskReader = DiskIOReader()
  let first = diskReader.read(date: Date(), limit: 5)
  precondition(first.points.values.allSatisfy { $0.last?.rate == nil })
  Thread.sleep(forTimeInterval: 1)
  let second = diskReader.read(date: Date(), limit: 5)
  precondition(second.points.values.contains { $0.last?.rate != nil })
  print("PASS disk capacity pools, rates, valid zero, missing/reset/gap, live physical driver samples", second.points.mapValues { $0.last?.rate })
  let now = Date()
  precondition(Frame([]).swap == nil)
  precondition(SwapUsage(used: 1, total: 0) == nil)
  precondition(SwapUsage(used: 129, total: 128) == nil)
  let unallocated = SwapUsage(used: 0, total: 0)
  precondition(unallocated?.used == 0 && unallocated?.percentage == nil)
  precondition(SwapUsage(used: 0, total: 128)?.percentage == 0)
  precondition(SwapUsage(used: 128, total: 128)?.percentage == 100)
  let swap = SwapUsage(used: 6 << 30, total: 16 << 30)
  let memory = Frame([Sample(date: now, values: [nil, nil, 81])], swap: swap)
  precondition(memory.swap?.percentage == 37.5 && memory.memoryHistory.peak == 81)
  precondition(memory.memoryHistory.duration == 36000 && memory.live[2].duration == 60)
  print("PASS swap allocation, missing, zero, full, 64-bit sizes and separate RAM history")
  let before = CoreTicks(user: 1, system: 4, idle: 5, nice: 0)
  precondition(
    CoreReader.percent(CoreTicks(user: 5, system: 5, idle: 20, nice: 0), since: before) == 25)
  precondition(CoreReader.percent(before, since: before) == nil)
  precondition(
    CoreReader.percent(CoreTicks(user: 1, system: 4, idle: 15, nice: 0), since: before) == 0)
  precondition(
    CoreReader.percent(
      CoreTicks(user: 0, system: 0, idle: 1, nice: 0),
      since: CoreTicks(user: .max, system: 0, idle: 0, nice: 0)) == 50)
  for width in [1, 4, 8, 12, 16, 24, 32, 48, 64, 128] {
    let values = (0..<width).map { NSNumber(value: $0 % 101) }
    let device = GPUReading(stats: ["Core Utilization %": values], count: width)
    precondition(device.cores.count == width && device.cores.first! == 0)
    let dynamic = Frame([], cpuCores: values.map { $0.doubleValue }, gpu: device)
    precondition(dynamic.cpuCores.count == width && dynamic.gpu.count == width)
    precondition(GPUReading(stats: ["Core Utilization %": values], count: width + 1).cores.isEmpty)
  }
  let stages = GPUReading(
    stats: ["Device Utilization %": 8, "Renderer Utilization %": 0, "Tiler Utilization %": 22],
    count: 12)
  precondition(stages.cores.isEmpty && stages.stages == [8, 0, 22])
  precondition(GPUReading().count == nil && GPUReading().cores.isEmpty)
  print("PASS dynamic hardware counts, counter wrap, GPU stage fallback and missing data")
  precondition(Preferences.threshold(0) == 90 && Preferences.threshold(95) == 95)
  precondition(Preferences.threshold(98) == 90)
  var alert = LoadWarning()
  func read(_ time: Double, _ values: [Double?], threshold: Int = 90) -> Set<Int> {
    alert.update(
      Sample(date: now.addingTimeInterval(time), values: values, cadence: 3), threshold: threshold)
    return alert.active
  }
  precondition(read(0, [89.9, nil, 0]).isEmpty)
  precondition(read(3, [90, 0, 91]) == [0, 2])
  precondition(read(6, [85, 88, 84.9]) == [0])
  precondition(read(9, [nil, 90, 88]) == [1])
  precondition(read(12, [0, nil, 0]).isEmpty)
  precondition(read(15, [0, 0, 95]) == [2])
  precondition(read(45, [0, 0, 87]).isEmpty)
  precondition(read(48, [0, 0, 85], threshold: 85) == [2])
  precondition(read(48, [0, 0, 85], threshold: 90).isEmpty)
  precondition(read(51, [.nan, 101, -1]).isEmpty)
  let mark = AppleMark.outline(in: NSRect(x: 0, y: 0, width: 100, height: 100))
  precondition(mark.contains(NSPoint(x: 50, y: 41)))
  for x: CGFloat in [12, 88] {
    precondition(!mark.contains(NSPoint(x: x, y: 41)) && mark.contains(NSPoint(x: x, y: 60)))
  }
  print("PASS both bites, per-resource load alerts, hysteresis, missing values and sleep gaps")
  precondition(Preferences.interval(0) == 3 && Preferences.interval(11) == 3)
  precondition((3...10).allSatisfy { Preferences.interval($0) == $0 })
  precondition(
    Preferences.chinese("auto", preferred: "zh-Hant-TW")
      && Preferences.chinese("auto", preferred: "zh_CN"))
  precondition(
    !Preferences.chinese("auto", preferred: "de-DE") && !Preferences.chinese("auto", preferred: nil)
  )
  precondition(
    !Preferences.chinese("en", preferred: "zh") && Preferences.chinese("zh", preferred: "en-US"))
  let legacyFile = temp.appending(path: "old.sqlite3")
  var db: OpaquePointer?
  precondition(sqlite3_open(legacyFile.path, &db) == SQLITE_OK)
  precondition(
    sqlite3_exec(
      db, "CREATE TABLE samples(t REAL PRIMARY KEY,c REAL,g REAL,m REAL) WITHOUT ROWID", nil, nil,
      nil) == SQLITE_OK)
  precondition(
    sqlite3_exec(
      db, "INSERT INTO samples VALUES(\(now.timeIntervalSinceReferenceDate-10),23,0,45)", nil, nil,
      nil) == SQLITE_OK)
  sqlite3_close(db)
  let upgraded = History(temp.appending(path: "old.json"), now: now)
  precondition(upgraded.points.first?.cadence == 2 && upgraded.points.first?.values[0] == 23)
  upgraded.append(Sample(date: now, values: [1, 2, 3], cadence: 10))
  upgraded.flush()
  precondition(
    History(temp.appending(path: "old.json"), now: now).points.map(\.cadence) == [2, 10])
  let slow = History(temp.appending(path: "slow.json"), now: now)
  for age in [40, 20, 10, 0] {
    slow.append(
      Sample(date: now.addingTimeInterval(-Double(age)), values: [20, nil, 50], cadence: 10))
  }
  slow.flush()
  let stored = History(temp.appending(path: "slow.json"), now: now)
  let trend = Series(stored.points, index: 0, now: now, duration: 60)
  precondition(stored.points.count == 4 && stored.points.last?.cadence == 10)
  precondition(trend.segments.count == 2 && trend.nearest(0.94)?.values[0] == 20)
  precondition(TaskRow.delta(0, 10_000_000_000, nanoseconds: 1e10, limit: 12.5) == 100)
  let preview = Monitor(persist: false, run: false)
  preview.setInterval(10)
  precondition(preview.seconds == 10 && preview.timer?.timeInterval == 10)
  let original = preview.timer
  preview.setInterval(3)
  precondition(original?.isValid == false && preview.timer?.timeInterval == 3)
  preview.stop()
  print(
    "PASS language selection, live timer replacement, 10s sampling, persistent cadence and gaps")
  func sample(_ seconds: Double, _ cpu: Double?, _ gpu: Double? = nil) -> Sample {
    Sample(date: now.addingTimeInterval(seconds), values: [cpu, gpu, 64])
  }
  let input = [
    sample(-10, 0, 100), sample(-8, 99, 0), sample(-6, nil, 0), sample(-4, 3), sample(-2, 8),
    sample(0, 1),
  ]
  let plot = Series(input, index: 0, now: now, duration: 60, columns: 1)
  precondition(plot.peak == 99 && plot.segments.count == 2)
  precondition(plot.segments.first?.first?.value == 0 && plot.segments.last?.last?.value == 1)
  precondition(plot.nearest(0.9)?.values[0] == nil && plot.nearest(1)?.values[0] == 1)
  precondition(plot.nearest(0.1) == nil)
  precondition(
    Series([sample(-10, 1), sample(0, 2)], index: 0, now: now, duration: 60).segments.count == 2)
  precondition(sample(0, -1, 101).values == [nil, nil, 64])
  precondition(validLoad(.nan) == nil && validLoad(0) == 0 && validLoad(100) == 100)
  let file = temp.appending(path: "upgrade.json")
  try JSONEncoder().encode([sample(-180, 3), sample(-150, 0), sample(-36002, 99)]).write(to: file)
  let history = History(file, now: now)
  precondition(history.points.count == 2 && history.points.last?.legacy == true)
  input.forEach(history.append)
  history.flush()
  let restored = History(file, now: now)
  precondition(!restored.failed && restored.points.count == 8)
  precondition(restored.points[4].values == [nil, 0, 64])
  restored.append(sample(-3, 50))
  restored.flush()
  let rollback = History(file, now: now)
  precondition(rollback.points.last?.values[0] == 50 && rollback.points.count == 7)
  let bad = History(temp.appending(path: "large/unwritable.json"))
  bad.append(sample(0, 1))
  bad.flush()
  precondition(bad.failed && bad.points.count == 1)
  let full = (0...18000).map { i in
    let value = i == 5321 ? 100 : Double(i % 21)
    return Sample(date: now.addingTimeInterval(Double(i - 18000) * 2), values: [value, 0, value])
  }
  let start = ProcessInfo.processInfo.systemUptime
  let f = Frame(full)
  let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
  precondition(f.memoryHistory.segments.count == 1 && f.memoryHistory.segments[0].count <= 724)
  precondition(f.memoryHistory.segments[0].contains(where: { $0.value == 100 }))
  precondition(f.live[0].samples.count == 31 && f.live[1].peak == 0)
  print(
    "PASS time, gaps, hover, persistence, rollback, missing vs zero, 18001 samples ->",
    f.memoryHistory.segments[0].count, "vertices; frame ms", ms)
  func row(_ pid: Int32, _ cpu: Double?) -> TaskRow {
    TaskRow(pid: pid, born: 1, name: "test", ram: UInt64(pid), cpu: cpu, gpu: cpu, allowed: false)
  }
  let rows = [row(3, nil), row(2, 0), row(1, 0), row(4, 240)]
  for i in 0..<2 {
    precondition(
      rows.sorted { $0.precedes($1, key: i, descending: true) }.map(\.pid) == [4, 1, 2, 3])
    precondition(
      rows.sorted { $0.precedes($1, key: i, descending: false) }.map(\.pid) == [1, 2, 4, 3])
  }
  precondition(
    rows.sorted { $0.precedes($1, key: 2, descending: true) }.map(\.pid) == [4, 3, 2, 1])
  precondition(TaskRow.delta(0, 0, nanoseconds: 1e9) == 0)
  precondition(TaskRow.delta(100, 0, nanoseconds: 1e9) == nil)
  precondition(TaskRow.delta(0, .max, nanoseconds: 1e9) == nil)
  precondition(TaskRow.delta(0, 2_000_000_000, nanoseconds: 1e9) == 200)
  precondition(TaskRow.delta(0, 10, nanoseconds: 6e9) == nil)
  precondition(Hardware.storage(251_000_000_000) == "251.0 GB")
  let capacity = MachineCapacity(threads: 10, bytes: 16 << 30)
  let busy = TaskRow(pid: 5, born: 1, name: "busy", ram: 4 << 30, cpu: 250, gpu: 72, allowed: false)
  precondition(capacity.share(busy, 0) == 25 && capacity.share(busy, 2) == 25)
  precondition(capacity.share(busy, 1) == nil)
  precondition(capacity.share(row(1, 100), 0) == 10 && capacity.share(row(1, 1000), 0) == 100)
  precondition(capacity.share(row(1, 0), 0) == 0 && capacity.share(row(1, nil), 0) == nil)
  precondition(MachineCapacity(threads: 0, bytes: 0).share(busy, 2) == nil)
  precondition(MachineCapacity.label(0) == "0.00%" && MachineCapacity.label(0.001) == "<0.01%")
  var known = row(8, 0)
  known.deviceGPUPercent = 0
  var active = row(9, nil)
  active.deviceGPUPercent = 60
  var invalid = row(10, nil)
  invalid.deviceGPUPercent = 104
  precondition(capacity.share(invalid, 1) == nil)
  precondition(MachineCapacity.quietGPU(1, capacity.share(busy, 1)))
  precondition(MachineCapacity.quietGPU(1, capacity.share(known, 1)))
  precondition(!MachineCapacity.quietGPU(1, capacity.share(active, 1)))
  precondition(!MachineCapacity.quietGPU(1, 0.001))
  precondition(!MachineCapacity.quietGPU(0, 0) && !MachineCapacity.quietGPU(2, nil))
  let measured = [busy, known, active]
  for reverse in [true, false] {
    let ids = measured.sorted { $0.precedes($1, key: 1, descending: reverse, capacity: capacity) }
      .map(\.pid)
    precondition(ids == (reverse ? [9, 8, 5] : [8, 9, 5]))
  }
  for key in [0, 2] {
    let low = row(1, 0.021)
    let high = row(2, 0.022)
    precondition(
      MachineCapacity.label(capacity.share(low, key)!)
        == MachineCapacity.label(capacity.share(high, key)!))
    precondition(high.precedes(low, key: key, descending: true, capacity: capacity))
  }
  print("PASS whole-machine shares, unavailable GPU, unrounded sorting and tiny values")
  print("PASS CPU/GPU deltas, sorting and PID tie break")
}
