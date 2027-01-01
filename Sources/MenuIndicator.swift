import AppKit

struct LoadWarning {
  private(set) var active: Set<Int> = []
  private var last: Date?
  private var previousThreshold: Int?

  mutating func update(_ sample: Sample, threshold: Int) {
    // Release each resource separately so a different metric in the dead band
    // cannot hold an unrelated warning open.
    if let last {
      let dt = sample.date.timeIntervalSince(last)
      if dt < 0 || dt > sample.tolerance || previousThreshold != threshold { active.removeAll() }
    }
    for i in 0..<3 {
      let limit = Double(threshold - (active.contains(i) ? 5 : 0))
      if let value = sample.values[i], value >= limit {
        active.insert(i)
      } else {
        active.remove(i)
      }
    }
    last = sample.date
    previousThreshold = threshold
  }
}

// Only the three system counters are needed here. This also runs when there
// is no dashboard frame because the main window is closed or minimized.
final class MenuIndicator: NSObject {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private var warning = LoadWarning()
  private var sample: Sample?
  private var flashTimer: Timer?
  private var previewTimer: Timer?
  private var bright = true
  private(set) var threshold: Int
  private let defaults: UserDefaults
  private let reduceMotion: () -> Bool

  init(
    defaults: UserDefaults = .standard,
    reduceMotion: @escaping () -> Bool = {
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
  ) {
    self.defaults = defaults
    self.reduceMotion = reduceMotion
    threshold = Preferences.threshold(defaults.integer(forKey: Preferences.thresholdKey))
    super.init()
    item.button?.imagePosition = .imageOnly
    item.button?.imageScaling = .scaleNone
    NotificationCenter.default.addObserver(
      self, selector: #selector(defaultsChanged),
      name: UserDefaults.didChangeNotification, object: defaults)
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.addObserver(
      self, selector: #selector(motionChanged),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    workspace.addObserver(
      self, selector: #selector(reset),
      name: NSWorkspace.willSleepNotification, object: nil)
    updateButton()
  }

  func receive(_ point: Sample) {
    sample = point
    warning.update(point, threshold: threshold)
    updateButton()
  }

  @objc private func defaultsChanged() {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.threshold = Preferences.threshold(
        self.defaults.integer(forKey: Preferences.thresholdKey))
      if let point = self.sample { self.warning.update(point, threshold: self.threshold) }
      self.updateButton()
    }
  }

  @objc private func motionChanged() { updateButton() }

  func preview() {
    previewTimer?.invalidate()
    let timer = Timer(timeInterval: 4, repeats: false) { [weak self] _ in
      self?.previewTimer = nil
      self?.updateButton()
    }
    timer.fireDate = Date().addingTimeInterval(4)
    previewTimer = timer
    RunLoop.main.add(timer, forMode: .common)
    updateButton()
  }

  private func updateButton() {
    guard let button = item.button else { return }
    let alarm = !warning.active.isEmpty
    let red = alarm || previewTimer != nil
    if red && !reduceMotion() {
      if flashTimer == nil {
        bright = true
        let timer = Timer(timeInterval: 0.65, repeats: true) { [weak self] _ in
          guard let self else { return }
          self.bright.toggle()
          self.item.button?.image = self.bright ? AppleMark.red : AppleMark.dimRed
        }
        timer.fireDate = Date().addingTimeInterval(0.65)
        timer.tolerance = 0.05
        flashTimer = timer
        RunLoop.main.add(timer, forMode: .common)
      }
    } else {
      flashTimer?.invalidate()
      flashTimer = nil
      bright = true
    }
    let image = red ? (bright ? AppleMark.red : AppleMark.dimRed) : AppleMark.normal
    if button.image !== image { button.image = image }
    let metrics = ["CPU", "GPU", tr("内存占用", "RAM usage")]
    var lines = [tr("打开 OhMyMac", "Open OhMyMac")]
    if previewTimer != nil { lines.append(tr("提醒预览", "Alert preview")) }
    if alarm {
      let resources = warning.active.sorted().map { metrics[$0] }.joined(separator: " / ")
      lines.append(tr("资源占用提醒", "Resource usage alert") + " · " + resources)
    }
    if let sample {
      lines.append(
        metrics.indices.map { metrics[$0] + " " + percent(sample.values[$0]) }.joined(
          separator: "   "))
    }
    let text = lines.joined(separator: "\n")
    if button.toolTip != text {
      button.toolTip = text
      button.setAccessibilityLabel(text)
    }
  }

  @objc private func reset() {
    previewTimer?.invalidate()
    previewTimer = nil
    sample = nil
    warning = LoadWarning()
    updateButton()
  }

  func stop() {
    NotificationCenter.default.removeObserver(self)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    reset()
    NSStatusBar.system.removeStatusItem(item)
  }
}
