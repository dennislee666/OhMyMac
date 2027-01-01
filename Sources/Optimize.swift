import AppKit

// Explicitly eligible, ordinary single-user desktop apps. Unknown software is protected.
enum IdlePolicy {
  static let duration: TimeInterval = 30 * 60
  static let maxCPU = 0.5 // one logical core, not an entire machine
  static let maxGPU = 3.0 // conservative whole-device gate, not attributed to any app
  static let supported: Set<String> = [
    "com.apple.calculator", "com.apple.dictionary", "com.apple.preview", "com.apple.textedit",
    "com.apple.stickies", "com.apple.chess", "com.apple.fontbook", "com.apple.grapher",
    "com.apple.iwork.pages", "com.apple.iwork.numbers", "com.apple.iwork.keynote",
    "com.microsoft.word", "com.microsoft.excel", "com.microsoft.powerpoint",
  ]
  static func eligible(bundle: String?, regular: Bool, hidden: Bool, active: Bool) -> Bool {
    guard let bundle else { return false }
    return regular && hidden && !active && supported.contains(bundle.lowercased())
  }
  static func quietGPU(_ value: Double?) -> Bool {
    guard let value = validLoad(value) else { return false }
    return value <= maxGPU
  }
}
struct IdleApp: Equatable {
  let pid: Int32
  let name, bundle, path: String
  let activation: UInt64
}
struct IdleObservation {
  let app: IdleApp
  let metrics: IdleProbe
  var id: String { "\(app.pid)-\(metrics.born)" }
}
struct IdleEvidence {
  let observation: IdleObservation
  let last: TimeInterval
  let start: TimeInterval

  var duration: TimeInterval { last - start }
  var ready: Bool { duration >= IdlePolicy.duration }
  static func quiet(_ previous: IdleObservation, _ next: IdleObservation, elapsed: TimeInterval) -> Bool {
    let a = previous.metrics, b = next.metrics
    guard previous.app == next.app, a.born == b.born, a.children == 0, b.children == 0,
      b.cpu >= a.cpu, a.reads == b.reads, a.writes == b.writes,
      elapsed >= 0, elapsed.isFinite
    else { return false }
    if elapsed < 0.1 { return a.cpu == b.cpu }
    let cpu = Double(b.cpu - a.cpu) * nsPerCPUTick * 100 / (elapsed * 1e9)
    return cpu.isFinite && cpu <= IdlePolicy.maxCPU
  }
  static func next(_ prior: IdleEvidence?, _ sample: IdleObservation, at now: TimeInterval,
    limit: TimeInterval, gpu: Double?, reset: Bool
  ) -> IdleEvidence? {
    guard now.isFinite, sample.metrics.born > 0, sample.metrics.children == 0,
      IdlePolicy.quietGPU(gpu) else { return nil }
    guard let prior, !reset, now > prior.last, now - prior.last <= limit,
      quiet(prior.observation, sample, elapsed: now - prior.last)
    else { return IdleEvidence(observation: sample, last: now, start: now) }
    return IdleEvidence(observation: sample, last: now, start: prior.start)
  }
  func canQuit(_ fresh: IdleObservation, now: TimeInterval, maxAge: TimeInterval, gpu: Double?) -> Bool {
    ready && now >= last && now - last <= maxAge && IdlePolicy.quietGPU(gpu)
      && Self.quiet(observation, fresh, elapsed: now - last)
  }
}
struct IdleSuggestion: Identifiable {
  let evidence: IdleEvidence
  var id: String { evidence.observation.id }
  var name: String { evidence.observation.app.name }
  var pid: Int32 { evidence.observation.app.pid }
  var memory: UInt64 { evidence.observation.metrics.ram }
  var minutes: Int { Int(evidence.duration / 60) }
}
struct ResourceReading {
  let sample: Sample
  let swap: SwapUsage?
  var memoryBytes: UInt64? {
    validLoad(sample.values[2]).map { UInt64(Double(physical) * $0 / 100) }
  }
}
struct OptimizeReport {
  let before, after: ResourceReading
  let exited, waiting, skipped: [String]
  let movedCaches: Int
  let cacheBytes: UInt64
  let cacheFailures: [String]
}
final class Optimizer: ObservableObject {
  @Published private(set) var suggestions = [IdleSuggestion]()
  @Published private(set) var eligibleCount = 0
  @Published private(set) var longest = 0
  @Published private(set) var current: ResourceReading?
  @Published private(set) var caches = [Candidate]()
  @Published private(set) var scanning = false
  @Published private(set) var cacheScanned = false
  @Published private(set) var busy = false
  @Published private(set) var result: OptimizeReport?
  var needsMeasurement: Bool { busy }
  private var tracks = [Int32: IdleEvidence]()
  private var serials = [Int32: UInt64]()
  private var observer: NSObjectProtocol?
  private var terminationObserver: NSObjectProtocol?
  private var ageLimit: TimeInterval = 5.5
  private struct Run {
    let before: ResourceReading
    let requested: [IdleSuggestion]
    let skipped: [String]
    var moved = 0
    var bytes: UInt64 = 0
    var failures = [String]()
    var readyAfter: TimeInterval?
  }
  private var run: Run?
  private let workspaceObserved: Bool
  init(observeWorkspace: Bool = true) {
    workspaceObserved = observeWorkspace
    if observeWorkspace {
      let center = NSWorkspace.shared.notificationCenter
      observer = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
        object: nil, queue: .main) { [weak self] event in
        guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        else { return }
        self?.invalidate(app.processIdentifier)
      }
      terminationObserver = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
        object: nil, queue: .main) { [weak self] event in
        if let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
          self?.invalidate(app.processIdentifier)
        }
      }
    }
  }
  func preview(_ reading: ResourceReading, suggestions: [IdleSuggestion] = [], caches: [Candidate] = []) {
    guard !workspaceObserved else { return }
    current = reading
    self.suggestions = suggestions
    self.caches = caches
    self.cacheScanned = true
  }
  deinit {
    let center = NSWorkspace.shared.notificationCenter
    if let observer { center.removeObserver(observer) }
    if let terminationObserver { center.removeObserver(terminationObserver) }
  }
  private func invalidate(_ pid: Int32) {
    serials[pid, default: 0] &+= 1
    tracks.removeValue(forKey: pid)
    suggestions.removeAll { $0.pid == pid }
  }
  private func target(_ app: NSRunningApplication) -> IdleApp? {
    guard !app.isTerminated, app.processIdentifier > 1, app.processIdentifier != getpid(),
      IdlePolicy.eligible(bundle: app.bundleIdentifier, regular: app.activationPolicy == .regular,
        hidden: app.isHidden, active: app.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier),
      let bundle = app.bundleIdentifier, let path = app.bundleURL?.standardizedFileURL.path
    else { return nil }
    return IdleApp(pid: app.processIdentifier, name: app.localizedName ?? bundle,
      bundle: bundle, path: path, activation: serials[app.processIdentifier, default: 0])
  }
  // Capture in the main queue, probe counters asynchronously. Never persist usage per app.
  func capture() -> [IdleApp] {
    let apps = NSWorkspace.shared.runningApplications
    let pids = Set(apps.map(\.processIdentifier))
    serials = serials.filter { pids.contains($0.key) }
    return apps.compactMap(target)
  }
  func observe(_ observations: [IdleObservation], point: Sample, swap: SwapUsage?, gpuForIdle: Double?,
    monotonic: TimeInterval, reset: Bool, cadence: Int, publishUI: Bool = true
  ) {
    ageLimit = Double(cadence) + 2.5
    let readings = ResourceReading(sample: point, swap: swap)
    if publishUI { current = readings }
    var next = [Int32: IdleEvidence]()
    for value in observations {
      guard let app = NSRunningApplication(processIdentifier: value.app.pid),
        target(app) == value.app, sameProcess(value.app.pid, value.metrics.born) != 0 else { continue }
      next[value.app.pid] = IdleEvidence.next(tracks[value.app.pid], value, at: monotonic,
        limit: ageLimit, gpu: gpuForIdle, reset: reset)
    }
    tracks = next
    if publishUI {
      eligibleCount = next.count
      longest = next.values.map { Int($0.duration / 60) }.max() ?? 0
      suggestions = next.values.filter(\.ready).map { IdleSuggestion(evidence: $0) }
        .sorted { $0.memory == $1.memory ? $0.pid < $1.pid : $0.memory > $1.memory }
    }
    if let run, let end = run.readyAfter, monotonic >= end {
      let waiting = run.requested.filter {
        guard let app = NSRunningApplication(processIdentifier: $0.pid) else { return false }
        return !app.isTerminated
      }
      let stillOpen = Set(waiting.map(\.id))
      result = OptimizeReport(before: run.before, after: readings,
        exited: run.requested.filter { !stillOpen.contains($0.id) }.map(\.name),
        waiting: waiting.map(\.name), skipped: run.skipped,
        movedCaches: run.moved, cacheBytes: run.bytes, cacheFailures: run.failures)
      self.run = nil
      busy = false
      scanCaches()
    }
  }
  func scanCaches() {
    guard workspaceObserved, !busy, !scanning else { return }
    scanning = true
    DispatchQueue.global(qos: .utility).async {
      let scan = FinderScan()
      scan.scan(fm.homeDirectoryForCurrentUser.appending(path: "Library/Caches"), .cache)
      let found = scan.items.filter { $0.kind == .cache }.sorted { $0.bytes > $1.bytes }
      DispatchQueue.main.async {
        self.caches = found
        self.scanning = false
        self.cacheScanned = true
      }
    }
  }
  // All entries must be explicitly selected and confirmed by the caller. Never kill or force-quit.
  func apply(appIDs: Set<String>, cacheIDs: Set<String>) {
    guard workspaceObserved, !busy, !scanning, (!appIDs.isEmpty || !cacheIDs.isEmpty), let before = current,
      Date().timeIntervalSince(before.sample.date) >= 0,
      Date().timeIntervalSince(before.sample.date) <= ageLimit else { return }
    busy = true
    result = nil
    let selected = suggestions.filter { appIDs.contains($0.id) }
    var skipped = appIDs.subtracting(selected.map(\.id)).map { _ in tr("已变化的应用", "Changed app") }
    var requested = [IdleSuggestion]()
    for item in selected {
      let evidence = item.evidence
      let old = evidence.observation
      guard let app = NSRunningApplication(processIdentifier: item.pid),
        target(app) == old.app, sameProcess(item.pid, old.metrics.born) != 0
      else { skipped.append(item.name); continue }
      var raw = IdleProbe()
      guard readIdleProbe(item.pid, &raw) != 0,
        let live = target(app),
        evidence.canQuit(IdleObservation(app: live, metrics: raw),
          now: ProcessInfo.processInfo.systemUptime, maxAge: ageLimit, gpu: GPUReading.read().idleLoad),
        target(app) == old.app, sameProcess(item.pid, old.metrics.born) != 0,
        app.terminate()
      else { skipped.append(item.name); continue }
      requested.append(item)
      invalidate(item.pid)
    }
    let batch = caches.filter { cacheIDs.contains($0.id) && $0.kind == .cache }
    let missing = cacheIDs.subtracting(batch.map(\.id)).map { _ in tr("已变化的缓存", "Changed cache") }
    run = Run(before: before, requested: requested, skipped: skipped, failures: missing)
    DispatchQueue.global(qos: .utility).async {
      var moved = 0
      var bytes: UInt64 = 0
      var failures = missing
      for item in batch {
        guard item.kind == .cache, item.unchanged() else {
          failures.append(item.id); continue
        }
        do {
          try fm.trashItem(at: item.url, resultingItemURL: nil)
          moved += 1
          bytes += item.bytes
        } catch { failures.append(item.id) }
      }
      DispatchQueue.main.async {
        self.run?.moved = moved
        self.run?.bytes = bytes
        self.run?.failures = failures
        self.run?.readyAfter = ProcessInfo.processInfo.systemUptime + 12
      }
    }
  }
}
