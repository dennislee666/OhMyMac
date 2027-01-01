import AppKit

// This isolated harness exercises the same Monitor model as the status-bar app.
// It does not install, mutate or terminate personal apps. No history writes.
@main struct FootprintSmoke {
  static func cpuTime() -> (Double, UInt64) {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
    return (seconds(usage.ru_utime) + seconds(usage.ru_stime), UInt64(max(0, usage.ru_maxrss)))
  }
  static func main() {
    _ = NSApplication.shared
    let model = Monitor(persist: false)
    model.setInterval(3)
    var samples = 0
    model.onSample = { _ in samples += 1 }
    func measure(_ title: String, visible: Bool) {
      model.visible = visible
      // Let visibility state and a full sample settle before measuring.
      RunLoop.main.run(until: Date().addingTimeInterval(4))
      let initial = cpuTime()
      let start = ProcessInfo.processInfo.systemUptime
      let count = samples
      RunLoop.main.run(until: Date().addingTimeInterval(12))
      let after = cpuTime()
      let duration = ProcessInfo.processInfo.systemUptime - start
      let averageCPU = 100 * (after.0 - initial.0) / duration
      precondition(samples - count >= 2)
      print(String(format: "%@ data-model sample: %.1fs, %d samples, self CPU %.3f%% of one core, process lifetime peak RSS %.1f MiB",
        title, duration, samples - count, averageCPU, Double(after.1) / 1048576))
    }
    measure("Visible", visible: true)
    let lastFrame = model.frame.sample.date
    measure("Hidden", visible: false)
    let delta = model.frame.sample.date.timeIntervalSince(lastFrame)
    precondition(delta <= 0.001)
    model.stop()
    model.queue.sync {}
    print("PASS hidden dashboard keeps menu samples but does not publish full frame; figures exclude GUI rendering/child commands.")
  }
}
