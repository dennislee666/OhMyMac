import SwiftUI

@main struct Render {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let mode = CommandLine.arguments.last ?? "live"
    let fixture = mode.hasPrefix("fixture") || mode == "missing"
    let model = Monitor(persist: false, run: !fixture)
    if fixture {
      let date = Date()
      var points = [Sample]()
      for i in 0...18000 {
        let t = Double(i)
        let wave = 0.5 + 0.5 * sin(t / 480)
        let cpu = (i % 1331 == 0) ? 98.0 : 10 + wave * 27 + 6 * sin(t / 90) + 3 * cos(t / 8)
        let gpu = (i % 871 < 290) ? 32 + wave * 43 : 5 + 5 * cos(t / 50)
        let memory = 47 + t / 700 + 7 * sin(t / 900) + 2 * cos(t / 95)
        if (9200..<10200).contains(i) { continue }
        let gpuValue: Double? = mode == "missing" || (5100..<6900).contains(i) ? nil : gpu
        points.append(
          Sample(date: date.addingTimeInterval((t - 18000) * 2), values: [cpu, gpuValue, memory]))
      }
      let requested = UserDefaults.standard.integer(forKey: "testCores")
      let width = (1...512).contains(requested) ? requested : ProcessInfo.processInfo.processorCount
      let bars = (0..<width).map { Double(($0 * 17) % 101) }
      let gpu =
        mode == "missing"
        ? GPUReading()
        : GPUReading(stats: ["Core Utilization %": bars.map { NSNumber(value: $0) }], count: width, name: "Test GPU")
      let swap = mode == "missing"
        ? nil
        : mode.hasPrefix("fixtureZero")
          ? SwapUsage(used: 0, total: 0) : SwapUsage(used: 1536 << 20, total: 4 << 30)
      let usage = VolumeUsage(capacity: 245_107_195_904, available: 57_000_000_000, format: "APFS")
      let external = VolumeUsage(capacity: 500_000_000_000, available: 351_000_000_000, format: "APFS")
      let data = (0..<21).map { i in DiskPoint(date: date.addingTimeInterval(Double(i - 20) * 3),
        rate: i == 6 ? nil : DiskRate(read: Double((i * 17) % 82), write: Double((i * 29) % 95))) }
      let disk = DiskFrame(devices: [
        DiskDevice(id: "disk0", name: "APPLE SSD", rawSize: 251_000_000_000, external: false, usage: usage),
        DiskDevice(id: "disk2", name: "External SSD", rawSize: 500_000_000_000, external: true, usage: external),
      ], network: [DiskDevice(id: "/Volumes/ExampleNAS", name: "NAS", rawSize: nil, external: true, usage: nil)],
        usage: DiskTopology.usage([(usage.capacity, usage.available), (external.capacity, external.available)]),
        points: ["disk0": data, "disk2": data, DiskFrame.totalID: data])
      model.frame = Frame(points, cpuCores: bars, gpu: gpu, swap: swap, disk: disk)
      let sampleApp = IdleApp(pid: 99000, name: "TextEdit", bundle: "com.apple.textedit", path: "/Example/TextEdit.app", activation: 0)
      let obs = IdleObservation(app: sampleApp, metrics: IdleProbe(born: 1, cpu: 0, ram: 120 << 20,
        reads: 0, writes: 0, children: 0))
      model.optimizer.preview(ResourceReading(sample: points.last!, swap: swap),
        suggestions: [IdleSuggestion(evidence: IdleEvidence(observation: obs, last: 2100, start: 0))])
    }
    let cleanup = mode.hasPrefix("cleanup") || mode.hasPrefix("fixtureDisk")
    let cleaner = Cleaner(previewOnly: cleanup)
    if cleanup {
      let base = URL(fileURLWithPath: "/Users/demo")
      let identity = Identity(URL(fileURLWithPath: "Info.plist"))!
      let examples: [(Kind, String, UInt64, String)] = [
        (.downloads, "Downloads/Studio-Installer.dmg", 1730, "added:132"),
        (.cache, "Library/Caches/Google/Chrome/Default/Cache/Cache_Data", 700, "Chrome"),
        (.apps, "Applications/Sample Studio.app", 385, "9"),
        (.largeFiles, "Documents/Archive.zip", 245, "usage:197"),
        (.trash, ".Trash/Export.mov", 185, ""),
        (.attachments, "Library/Mail/Attachments/Presentation.pdf", 62, ""),
      ]
      cleaner.items = examples.map { k, path, mb, detail in
        Candidate(
          url: base.appending(path: path), root: base, kind: k, bytes: mb << 20, detail: detail,
          identity: identity)
      }
      cleaner.result = (examples.count, 0, false)
    }
    let tab =
      cleanup
      ? 2
      : (mode.hasPrefix("startup") || mode.hasPrefix("fixtureStartup")) ? 4 : (mode.hasPrefix("network") || mode.hasPrefix("fixtureNetwork")) ? 3 : (mode.hasPrefix("settings") || mode.hasPrefix("fixtureSettings"))
        ? 6 : (mode.hasPrefix("tasks") || mode.hasPrefix("fixtureTasks")) ? 1 : (mode.hasPrefix("info") || mode.hasPrefix("fixtureInfo") || mode.hasPrefix("fixtureHealthAction")) ? 5 : 0
    let egress = EgressModel(fixture: true)
    egress.start()
    let attribution = StorageAttributionModel(fixture: true)
    if mode.hasPrefix("fixtureAttribution") || mode.hasPrefix("fixtureDiskAnalysisAction") {
      let categories: [StorageAttributionCategoryTotal] = StorageAttributionCategory.allCases.enumerated().map { i, category in
        let bytes = UInt64(62 - i * 6) * 1_000_000_000
        let path = "/Users/demo/" + category.rawValue
        let node = StorageAttributionDirectory(path: path, bytes: bytes, children: [StorageAttributionDirectory(path: path + "/Example", bytes: bytes / 2)])
        return StorageAttributionCategoryTotal(category: category, bytes: bytes, largestDirectories: [node])
      }
      attribution.preview(StorageAttributionResult(categories: categories, allocatedBytes: categories.reduce(0) { $0 + $1.bytes }, entries: 124520, unreadableEntries: 12, skippedMounts: 3, skippedSymlinks: 27, skippedSpecial: 4, permissionDeniedEntries: 10, cancelled: false, rootReadable: true), volume: VolumeUsage(capacity: 500_000_000_000, available: 130_000_000_000, format: "APFS"))
    }
    let actionID: String? = mode.hasPrefix("fixtureDiagnosisAction") ? "ohmymac.diagnosis" : mode.hasPrefix("fixtureHealthAction") ? "ohmymac.health" : mode.hasPrefix("fixtureOptimizeAction") ? "ohmymac.optimize" : mode.hasPrefix("fixtureDiskCleanupAction") ? "ohmymac.cleanup" : mode.hasPrefix("fixtureDiskAnalysisAction") ? "ohmymac.diskAnalysis" : nil
    let previewEntry: PreviewEntry? = actionID == "ohmymac.diagnosis" ? .diagnose : actionID == "ohmymac.health" ? .health : actionID == "ohmymac.optimize" ? .optimize : actionID == "ohmymac.cleanup" ? .cleanup : actionID == "ohmymac.diskAnalysis" ? .diskAnalysis : nil
    let view = NSHostingView(
      rootView: Group {
        if mode.hasPrefix("fixtureOptimize") && !mode.hasPrefix("fixtureOptimizeAction") {
          OptimizeView(optimizer: model.optimizer, cleanupBusy: false, close: {}).padding(18).frame(width: 850, height: 590).background(panelColor).foregroundColor(ThemeColors.label)
        } else if mode.hasPrefix("fixtureDiagnosis") && !mode.hasPrefix("fixtureDiagnosisAction") {
          DiagnosisView(model: model, fixture: DiagnosisInputs(pressure: .warning, startup: VolumeUsage(capacity: 245_000_000_000, available: 8_000_000_000, format: "APFS"), measuredAt: model.frame.sample.date))
            .frame(width: 850, height: 575).background(panelColor).foregroundColor(ThemeColors.label)
        } else if (mode.hasPrefix("fixtureHealth") && !mode.hasPrefix("fixtureHealthAction")) || mode.hasPrefix("health") {
          DeviceHealthView(model: model, fixture: mode.hasPrefix("fixtureHealth")).frame(width: 850, height: 575)
        } else if mode.hasPrefix("diagnosis") {
          DiagnosisView(model: model).frame(width: 850, height: 575)
        } else if mode.hasPrefix("fixtureAttribution") {
          StorageAttributionView(model: attribution, scanAllowed: false).frame(width: 850, height: 575)
        } else if mode.hasPrefix("fixtureDiskDetail") {
          DiskOverview(disk: model.frame.disk).padding(18).background(panelColor).foregroundColor(ThemeColors.label)
        } else {
          Dashboard(model: model, egress: egress, initialTab: tab, cleaner: cleaner, attribution: fixture ? attribution : nil, previewEntry: previewEntry, startup: StartupModel(fixture: fixture))
        }
      }
      .preferredColorScheme(ThemeMode.current().colorScheme)
      .overlay(alignment: .bottom) {
        if cleanup && !fixture {
          Text(tr("示例数据 · 清理界面验证", "Sample data · Cleanup preview")).foregroundColor(.orange).font(
            .caption)
        }
        if fixture { Text("测试数据 · 仅用于图表回归").foregroundColor(.orange).font(.caption) }
      })
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1080, height: 790), styleMask: [.titled, .resizable],
      backing: .buffered, defer: false)
    window.appearance = ThemeMode.current().appearance
    window.title = fixture ? "OhMyMac 测试数据" : "OhMyMac"
    window.contentView = view
    window.setContentSize(
      mode.lowercased().hasSuffix("small")
        ? NSSize(width: 920, height: 660) : NSSize(width: 1080, height: 790))
    window.ignoresMouseEvents = true
    window.center()
    window.orderFront(nil)
    DispatchQueue.main.asyncAfter(
      deadline: .now() + (mode == "live" || mode.hasPrefix("network") || mode.hasPrefix("startup") ? 10 : mode.hasPrefix("info") ? 6 : 4)
    ) {
      if mode.hasPrefix("fixtureNetwork") {
        for group in [EgressGroup.domestic, .international] {
          precondition(egress.results.contains { $0.endpoint.group == group })
        }
        print("PASS fixture domestic and overseas egress")
      }
      if actionID == "ohmymac.cleanup" {
        precondition(cleaner.items.allSatisfy { $0.kind != .cache } && cleaner.selected.isEmpty && cleaner.result?.0 == 1)
      } else if actionID != nil {
        precondition(window.attachedSheet != nil, "Expected detail sheet")
      }
      let capture = window.attachedSheet?.contentView ?? view
      capture.layoutSubtreeIfNeeded()
      let rep = capture.bitmapImageRepForCachingDisplay(in: capture.bounds)!
      capture.cacheDisplay(in: capture.bounds, to: rep)
      if let actionID { print("PASS fixture UI entry handler and resulting state: " + actionID) }
      try! rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: "Screenshots/\(mode).png"))
      egress.stop()
      model.stop()
      if actionID != nil {
        // AppKit may defer application termination while a test sheet is open.
        // The fixture has no persisted history or live mutations.
        if let sheet = window.attachedSheet { window.endSheet(sheet) }
        fflush(stdout)
        exit(0)
      }
      app.terminate(nil)
    }
    app.run()
  }
}
