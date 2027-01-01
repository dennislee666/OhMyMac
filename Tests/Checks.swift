import AppKit

@main struct Checks {
  static func main() throws {
    let temp = URL(fileURLWithPath: fm.currentDirectoryPath).appending(path: UUID().uuidString)
    try fm.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: temp) }
    let data = temp.appending(path: "history.json")
    let history = History(data)
    let now = Date()
    history.append(Sample(date: now.addingTimeInterval(-36001), values: [nil, nil, nil]))
    history.append(Sample(date: now, values: [10, 20, 30]))
    history.flush()
    precondition(history.points.count == 1 && History(data).points.first?.values == [10, 20, 30])
    let file = temp.appending(path: "large")
    try Data().write(to: file)
    let handle = try FileHandle(forWritingTo: file)
    try handle.truncate(atOffset: 100 << 20)
    try fm.createSymbolicLink(at: temp.appending(path: "alias"), withDestinationURL: file)
    let fresh = FinderScan()
    fresh.scan(temp, .downloads)
    precondition(fresh.items.isEmpty)
    try fm.setAttributes([.creationDate: now.addingTimeInterval(-100 * 86400),
      .modificationDate: now.addingTimeInterval(-100 * 86400)], ofItemAtPath: file.path)
    let scan = FinderScan()
    scan.scan(temp, .downloads)
    precondition(scan.items.count == 1 && scan.items[0].url.path == file.path)
    let result = scan.items[0]
    precondition(result.unchanged())
    precondition(Cleaner.automatic([result]).isEmpty)
    try handle.truncate(atOffset: 20 << 20)
    try handle.close()
    precondition(!result.unchanged())
    try fm.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
    let recent = FinderScan()
    recent.scan(temp, .attachments)
    precondition(recent.items.isEmpty)
    try fm.setAttributes(
      [.modificationDate: now.addingTimeInterval(-95 * 86400)], ofItemAtPath: file.path)
    let attachments = FinderScan()
    attachments.scan(temp, .attachments)
    precondition(attachments.items.count == 1)
    let cleaner = Cleaner()
    cleaner.apply(attachments.items)
    precondition(!cleaner.busy && cleaner.selected.isEmpty && fm.fileExists(atPath: file.path))
    let mockApp = temp.appending(path: "Sample.app")
    try fm.createDirectory(at: mockApp, withIntermediateDirectories: true)
    try Data(repeating: 7, count: 16384).write(to: mockApp.appending(path: "fixture"))
    let apps = FinderScan()
    apps.usage = { _ in nil }
    apps.scan(temp, .apps)
    precondition(apps.items.isEmpty)
    let limit = Calendar.current.date(byAdding: .month, value: -6, to: apps.now)!
    apps.usage = { _ in limit }
    apps.scan(temp, .apps)
    precondition(apps.items.isEmpty)
    apps.usage = { _ in limit.addingTimeInterval(-1) }
    apps.appRunning = { _ in true }
    apps.scan(temp, .apps)
    precondition(apps.items.isEmpty)
    apps.appRunning = { _ in false }
    apps.scan(temp, .apps)
    precondition(apps.items.count == 1 && apps.items[0].url.path == mockApp.path)
    let cache = FinderScan()
    cache.scan(temp, .cache)
    precondition(cache.items.isEmpty)
    let cacheDir = temp.appending(path: "Google/Chrome/Default/Cache/Cache_Data")
    try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    try Data().write(to: cacheDir.appending(path: "index"))
    let object = cacheDir.appending(path: "abcdef0123456789_0")
    try Data().write(to: object)
    cache.browserRunning = { _ in false }
    cache.scan(temp, .cache)
    precondition(cache.items.isEmpty)
    let out = try FileHandle(forWritingTo: object)
    let chunk = Data(repeating: 65, count: 1 << 20)
    for _ in 0..<101 { try out.write(contentsOf: chunk) }
    try out.close()
    cache.browserRunning = { _ in true }
    cache.scan(temp, .cache)
    precondition(cache.items.isEmpty)
    cache.browserRunning = { _ in false }
    cache.scan(temp, .cache)
    precondition(cache.items.count == 1 && cache.items.first?.source == tr("缓存", "Cache"))
    precondition(Cleaner.automatic([result, cache.items[0]]).map(\.id) == [cache.items[0].id])
    precondition(
      cache.items[0].tip.contains(tr("重新下载", "rebuildable")) && !cache.items[0].unchanged())
    try Data().write(to: cacheDir.appending(path: "important.txt"))
    precondition(cache.cacheSize(cacheDir) == nil)
    // A changed cache identity/layout must never be permanently removed.
    do { try QuickCacheRemoval.remove(cache.items[0], approvedRoot: temp, isRunning: { _ in false }); preconditionFailure("Unknown content accepted") }
    catch { precondition(fm.fileExists(atPath: cacheDir.appending(path: "important.txt").path)) }
    try fm.removeItem(at: cacheDir.appending(path: "important.txt"))
    let validCache = FinderScan()
    validCache.browserRunning = { _ in false }
    validCache.scan(temp, .cache)
    precondition(validCache.items.count == 1)
    do { try QuickCacheRemoval.remove(validCache.items[0], approvedRoot: temp, isRunning: { _ in true }); preconditionFailure("Active browser accepted") }
    catch { precondition(fm.fileExists(atPath: cacheDir.path)) }
    do { try QuickCacheRemoval.remove(result, approvedRoot: temp, isRunning: { _ in false }); preconditionFailure("Personal file accepted") }
    catch { precondition(fm.fileExists(atPath: file.path)) }
    let mixedCandidates = validCache.items + [result, attachments.items[0]]
    let cancelled = Cleaner.executeAutomatic(mixedCandidates, stopped: { true }, remove: { _ in
      preconditionFailure("Cancelled scan must not delete")
    })
    precondition(cancelled.removed.isEmpty && cancelled.remaining.count == mixedCandidates.count)
    let refused = Cleaner.executeAutomatic(mixedCandidates, stopped: { false }, remove: { candidate in
      try QuickCacheRemoval.remove(candidate, approvedRoot: temp, isRunning: { _ in true })
    })
    precondition(refused.removed.isEmpty && refused.failed.count == 1 && refused.remaining.count == mixedCandidates.count)
    let outcome = Cleaner.executeAutomatic(mixedCandidates, stopped: { false }, remove: { candidate in
      precondition(candidate.kind == .cache)
      try QuickCacheRemoval.remove(candidate, approvedRoot: temp, isRunning: { _ in false })
    })
    precondition(outcome.removed == Set([cacheDir.path]) && outcome.remaining.count == 2 && outcome.remaining.allSatisfy { $0.kind != .cache })
    precondition(!fm.fileExists(atPath: cacheDir.path) && fm.fileExists(atPath: file.path))
    let preview = Cleaner(previewOnly: true)
    preview.items = mixedCandidates
    preview.selected = Set(mixedCandidates.map(\.id))
    preview.quickClean()
    precondition(preview.items.count == 2 && preview.selected.isEmpty && preview.result?.0 == 1)
    print("PASS combined cleanup scan, cancel/refusal, cache-only automatic removal and unchecked review items")
    print("PASS Quick Clean permanent removal of isolated rebuildable fixture only; unknown, running and personal files rejected")
    let partial = temp.appending(path: "large.crdownload")
    try Data().write(to: partial)
    let partialHandle = try FileHandle(forWritingTo: partial)
    try partialHandle.truncate(atOffset: 200 << 20)
    try partialHandle.close()
    let check = FinderScan()
    check.scan(temp, .downloads)
    precondition(!check.items.contains { $0.url.path == partial.path })
    precondition(result.source == tr("下载", "Downloads") && !result.note.isEmpty)
    print(
      "PASS six-month cutoff, active/unknown apps, stale attachments, HTTP cache allowlist, partial downloads"
    )
    let trash = FinderScan()
    trash.scan(temp, .trash)
    precondition(trash.items.allSatisfy { !$0.unchanged() })
    let mixed = [trash.items[0], result]
    cleaner.selected = Set(mixed.map(\.id))
    cleaner.apply(mixed)
    precondition(!cleaner.busy)
    print("PASS history, file thresholds, symlink exclusion, identity, selection, trash scope")
    try regression(temp)
    networkRegression()
    try storageAttributionRegression()
    startupRegression()
    diagnosisRegression()
    deviceHealthRegression()
    themeRegression()
    var reader = CoreReader()
    let initial = reader.read()
    precondition(!initial.isEmpty && initial.allSatisfy { $0 == nil })
    let r = Reader()
    _ = cpuLoad()
    _ = r.tasks()
    Thread.sleep(forTimeInterval: 2)
    let cpu = cpuLoad()
    let ram = usedMemory()
    if let swap = SwapUsage.read() {
      precondition(swap.used <= swap.total)
      print("Swap used", swap.used, "of", swap.total, "bytes", percent(swap.percentage))
    } else {
      print("Swap unavailable in this environment")
    }
    let device = GPUReading.read()
    let gpu = device.load
    let cores = reader.read()
    let observed = cores.compactMap { $0 }
    precondition(
      cores.count == initial.count && !observed.isEmpty
        && observed.allSatisfy { (0...100).contains($0) })
    precondition(reader.read(reset: true).allSatisfy { $0 == nil })
    print(
      "Logical CPUs", cores.count, observed.map { percent($0) }, "GPU cores", device.count ?? 0,
      "reported individually", device.cores.count, "stages", device.stages.map(percent))
    let tasks = r.tasks()
    print(
      "CPU", cpu, "GPU", percent(gpu), "RAM", size(ram), "processes", tasks.count, "GPU available",
      tasks.filter { $0.gpu != nil }.count)
    precondition((0...100).contains(cpu) && ram > 0 && ram <= physical)
    precondition(tasks.contains { $0.cpu != nil && $0.ram > 0 })
    precondition(!tasks.contains { $0.pid == getpid() && $0.allowed })
    if let other = tasks.first(where: { $0.allowed }) {
      precondition(sameProcess(other.pid, other.born + 1) == 0)
    }
    let spin = ProcessInfo.processInfo.systemUptime
    while ProcessInfo.processInfo.systemUptime - spin < 0.45 {}
    let own = r.tasks().first { $0.pid == getpid() }
    guard let cpu = own?.cpu else { fatalError("own CPU counter unavailable") }
    print("CPU single thread probe", cpu)
    precondition(cpu > 45 && cpu < 140, "single-thread spin should consume about one core")
    print("PASS live probes")
  }
}
