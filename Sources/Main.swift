import SwiftUI

#if !MENU_TEST
  @main
#endif
final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let model: Monitor
  init(model: Monitor) {
    self.model = model
    super.init()
  }
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1090, height: 780),
    styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
  private(set) var indicator: MenuIndicator?
  static func main() {
    let app = NSApplication.shared
    let delegate = Delegate(model: Monitor())
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let menu = MenuIndicator()
    indicator = menu
    menu.item.button?.target = self
    menu.item.button?.action = #selector(show)
    model.onSample = { [weak menu] point in menu?.receive(point) }
    model.previewAlert = { [weak menu] in menu?.preview() }
    if !model.frame.live[0].samples.isEmpty { menu.receive(model.frame.sample) }
    window.title = "OhMyMac"
    applyTheme(ThemeMode.current())
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.contentView = NSHostingView(rootView: Dashboard(model: model, onThemeChange: { [weak self] mode in self?.applyTheme(mode) }))
    window.setContentSize(NSSize(width: 1080, height: 790))
    window.center()
    show()
  }
  private func applyTheme(_ mode: ThemeMode) {
    window.appearance = mode.appearance
    window.backgroundColor = ThemeColors.panelNS
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func applicationWillTerminate(_ notification: Notification) {
    model.onSample = nil
    indicator?.stop()
    model.stop()
  }
  func windowWillClose(_ notification: Notification) { model.visible = false }
  func windowDidMiniaturize(_ notification: Notification) { model.visible = false }
  func windowDidDeminiaturize(_ notification: Notification) { model.visible = true }
  @objc func show() {
    model.visible = true
    NSApp.activate(ignoringOtherApps: true)
    window.deminiaturize(nil)
    window.makeKeyAndOrderFront(nil)
  }
}
