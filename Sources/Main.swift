import SwiftUI

#if !MENU_TEST
  @main
#endif
@MainActor final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let model: Monitor
  let egress: EgressModel
  init(model: Monitor, egress: EgressModel? = nil) {
    self.model = model
    self.egress = egress ?? EgressModel()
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
    egress.start()
    installApplicationMenu()
    let menu = MenuIndicator()
    indicator = menu
    menu.item.button?.target = self
    menu.item.button?.action = #selector(statusClicked(_:))
    menu.item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    model.onSample = { [weak menu] point in menu?.receive(point) }
    model.previewAlert = { [weak menu] in menu?.preview() }
    if !model.frame.live[0].samples.isEmpty { menu.receive(model.frame.sample) }
    window.title = "OhMyMac"
    applyTheme(ThemeMode.current())
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.contentView = NSHostingView(rootView: Dashboard(model: model, egress: egress, onThemeChange: { [weak self] mode in self?.applyTheme(mode) }))
    window.setContentSize(NSSize(width: 1080, height: 790))
    window.center()
    show()
  }
  private func quitItem() -> NSMenuItem {
    let item = NSMenuItem(title: tr("退出 OhMyMac", "Quit OhMyMac"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    item.target = NSApp
    item.keyEquivalentModifierMask = [.command]
    return item
  }
  private func installApplicationMenu() {
    let main = NSMenu()
    let appItem = NSMenuItem(title: "OhMyMac", action: nil, keyEquivalent: "")
    let appMenu = NSMenu(title: "OhMyMac")
    appMenu.addItem(quitItem())
    appItem.submenu = appMenu
    main.addItem(appItem)
    NSApp.mainMenu = main
  }
  @objc private func statusClicked(_ sender: NSStatusBarButton) {
    if let event = NSApp.currentEvent, event.type == .rightMouseUp {
      let menu = NSMenu()
      let open = NSMenuItem(title: tr("打开 OhMyMac", "Open OhMyMac"), action: #selector(show), keyEquivalent: "")
      open.target = self
      menu.addItem(open)
      menu.addItem(.separator())
      menu.addItem(quitItem())
      NSMenu.popUpContextMenu(menu, with: event, for: sender)
    } else { show() }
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
    egress.stop()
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
