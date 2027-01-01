import SwiftUI

@main
final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let model = Monitor()
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1090, height: 780),
    styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
  var status: NSStatusItem!
  static func main() {
    let app = NSApplication.shared
    let delegate = Delegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    status.button?.image = NSImage(
      systemSymbolName: "waveform.path.ecg", accessibilityDescription: "OhMyMac")
    status.button?.target = self
    status.button?.action = #selector(show)
    status.button?.toolTip = tr("打开 OhMyMac", "Open OhMyMac")
    NotificationCenter.default.addObserver(
      self, selector: #selector(refreshLanguage), name: UserDefaults.didChangeNotification,
      object: nil)
    window.title = "OhMyMac"
    window.appearance = NSAppearance(named: .darkAqua)
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.backgroundColor = NSColor(panelColor)
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.contentView = NSHostingView(rootView: Dashboard(model: model))
    window.setContentSize(NSSize(width: 1080, height: 790))
    window.center()
    show()
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func applicationWillTerminate(_ notification: Notification) { model.stop() }
  func windowWillClose(_ notification: Notification) { model.visible = false }
  func windowDidMiniaturize(_ notification: Notification) { model.visible = false }
  func windowDidDeminiaturize(_ notification: Notification) { model.visible = true }
  @objc func refreshLanguage() {
    DispatchQueue.main.async { [weak self] in
      self?.status.button?.toolTip = tr("打开 OhMyMac", "Open OhMyMac")
    }
  }
  @objc func show() {
    model.visible = true
    NSApp.activate(ignoringOtherApps: true)
    window.deminiaturize(nil)
    window.makeKeyAndOrderFront(nil)
  }
}
