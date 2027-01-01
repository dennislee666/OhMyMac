import SwiftUI

@main struct Render {
  static func main() {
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
      model.frame = Frame(points, cpuCores: bars, gpu: gpu, swap: swap)
    }
    let cleanup = mode.hasPrefix("cleanup")
    let cleaner = Cleaner()
    if cleanup {
      let base = URL(fileURLWithPath: "/Users/demo")
      let identity = Identity(URL(fileURLWithPath: "Info.plist"))!
      let examples: [(Kind, String, UInt64, String)] = [
        (.downloads, "Downloads/Studio-Installer.dmg", 1730, ""),
        (.cache, "Library/Caches/Google/Chrome/Default/Cache/Cache_Data", 700, "Chrome"),
        (.apps, "Applications/Sample Studio.app", 385, "9"),
        (.downloads, "Downloads/Archive.zip", 245, ""),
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
      : mode.hasPrefix("settings")
        ? 4 : mode.hasPrefix("tasks") ? 1 : mode.hasPrefix("info") ? 3 : 0
    let view = NSHostingView(
      rootView: Dashboard(
        model: model, initialTab: tab, cleaner: cleaner
      )
      .overlay(alignment: .bottom) {
        if cleanup {
          Text(tr("示例数据 · 清理界面验证", "Sample data · Cleanup preview")).foregroundColor(.orange).font(
            .caption)
        }
        if fixture { Text("测试数据 · 仅用于图表回归").foregroundColor(.orange).font(.caption) }
      })
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1080, height: 790), styleMask: [.titled, .resizable],
      backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    window.title = fixture ? "OhMyMac 测试数据" : "OhMyMac"
    window.contentView = view
    window.setContentSize(
      mode.lowercased().hasSuffix("small")
        ? NSSize(width: 920, height: 660) : NSSize(width: 1080, height: 790))
    window.ignoresMouseEvents = true
    window.center()
    window.orderFront(nil)
    DispatchQueue.main.asyncAfter(
      deadline: .now() + (mode == "live" ? 63 : mode.hasPrefix("info") ? 6 : 4)
    ) {
      view.layoutSubtreeIfNeeded()
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try! rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: "Screenshots/\(mode).png"))
      model.stop()
      app.terminate(nil)
    }
    app.run()
  }
}
