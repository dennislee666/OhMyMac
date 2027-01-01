import AppKit

// Exercise our own status button and window only. No history writes or extra CPU load.
@main struct MenuSmoke {
  static func main() {
    let app = NSApplication.shared
    let model = Monitor(persist: false, run: false)
    let delegate = Delegate(model: model)
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      guard let menu = delegate.indicator, let button = menu.item.button else {
        fatalError("Missing status item")
      }
      func capture(_ phase: String) {
        guard let bitmap = button.bitmapImageRepForCachingDisplay(in: button.bounds) else { return }
        button.cacheDisplay(in: button.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: ".build/menu-\(phase).png"))
      }
      delegate.window.close()
      precondition(!model.visible && !delegate.window.isVisible)
      let system = model.onSample
      model.onSample = { reading in
        system?(reading)
        precondition(button.toolTip?.contains(percent(reading.values[2])) == true)
        precondition(model.frame.tasks.isEmpty && !delegate.window.isVisible)
        print("PASS real sample delivered with dashboard closed")
        func emit(_ cpu: Double) {
          system?(Sample(date: Date(), values: [cpu, nil, 10], cadence: 3))
        }
        emit(10)
        precondition(button.image?.isTemplate == true)
        capture("normal")
        emit(99)
        capture("red")
        precondition(button.image === AppleMark.red)
        precondition(button.toolTip?.contains("99.0%") == true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.88) {
          let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
          precondition(button.image === (reduced ? AppleMark.red : AppleMark.dimRed))
          capture("dim")
          emit(40)
          precondition(button.image === AppleMark.normal)
          button.performClick(nil)
          precondition(delegate.window.isVisible && model.visible)
          print("PASS warning, recovery and status button reopening; reduced motion:", reduced)
          model.previewAlert?()
          precondition(button.image === AppleMark.red)
          DispatchQueue.main.asyncAfter(deadline: .now() + 4.25) {
            precondition(button.image === AppleMark.normal)
            let steady = MenuIndicator(reduceMotion: { true })
            steady.receive(Sample(date: Date(), values: [nil, 99, 1]))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.88) {
              precondition(steady.item.button?.image === AppleMark.red)
              steady.stop()
              print("PASS preview expiration and steady reduced-motion alert")
              app.terminate(nil)
            }
          }
        }
      }
      model.tick()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 14) {
      fatalError("Status smoke test timed out")
    }
    withExtendedLifetime(delegate) { app.run() }
  }
}
