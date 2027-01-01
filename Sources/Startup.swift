import Foundation
import Security
import Combine
import Darwin

enum StartupScope: String, CaseIterable, Identifiable {
  case userAgent, globalAgent, appleAgent, globalDaemon, appleDaemon, registeredOnly
  var id: String { rawValue }
  var title: String {
    switch self {
    case .userAgent: return tr("用户启动项", "User LaunchAgent")
    case .globalAgent: return tr("全局登录代理", "Global LaunchAgent")
    case .appleAgent: return tr("系统登录代理", "Apple LaunchAgent")
    case .globalDaemon: return tr("系统后台服务", "Global LaunchDaemon")
    case .appleDaemon: return tr("Apple 系统服务", "Apple LaunchDaemon")
    case .registeredOnly: return tr("已注册服务 · 来源未知", "Registered · source unknown")
    }
  }
  var systemScope: Bool { self == .globalDaemon || self == .appleDaemon }
  var systemProtected: Bool { self != .userAgent }
}
enum StartupEnabled: String {
  case enabled, disabled, defaultNotDisabled, unknown
  var title: String {
    switch self {
    case .enabled: return tr("明确启用", "Enabled override")
    case .disabled: return tr("已关闭", "Disabled")
    case .defaultNotDisabled: return tr("默认 · 未禁用", "Default · not disabled")
    case .unknown: return tr("启用状态未知", "Enablement unknown")
    }
  }
}
enum StartupRunState: Equatable {
  case running(Int), waiting, notRegistered, unknown
  var title: String {
    switch self {
    case .running: return tr("运行中", "Running")
    case .waiting: return tr("已注册 · 未运行", "Registered · not running")
    case .notRegistered: return tr("未在域中注册", "Not registered")
    case .unknown: return tr("运行状态未知", "Runtime unknown")
    }
  }
}
struct StartupTrigger: Equatable {
  let text: String
  var onDemand: Bool = false
  static func parse(_ dict: [String: Any]) -> [StartupTrigger] {
    var result: [StartupTrigger] = []
    if dict["RunAtLoad"] as? Bool == true { result.append(StartupTrigger(text: tr("载入时启动", "On load"))) }
    if let keep = dict["KeepAlive"] {
      if keep as? Bool == true { result.append(StartupTrigger(text: tr("保持运行 / 重启", "Keep alive / restart"))) }
      else if let conditions = keep as? [String: Any], !conditions.isEmpty {
        result.append(StartupTrigger(text: tr("符合条件时保持运行", "Conditional keep alive")))
      }
    }
    if let seconds = dict["StartInterval"] as? Int, seconds > 0 {
      let value = seconds % 3600 == 0 ? tr("\(seconds / 3600) 小时", "\(seconds / 3600) h") :
        seconds % 60 == 0 ? tr("\(seconds / 60) 分钟", "\(seconds / 60) min") : tr("\(seconds) 秒", "\(seconds) s")
      result.append(StartupTrigger(text: tr("每 ", "Every ") + value))
    }
    if dict["StartCalendarInterval"] != nil { result.append(StartupTrigger(text: tr("日历定时", "Calendar schedule"))) }
    if dict["WatchPaths"] != nil || dict["QueueDirectories"] != nil {
      result.append(StartupTrigger(text: tr("文件/目录变化", "File/folder events")))
    }
    if dict["StartOnMount"] as? Bool == true { result.append(StartupTrigger(text: tr("卷挂载时", "On volume mount"))) }
    if dict["MachServices"] != nil || dict["Sockets"] != nil { result.append(StartupTrigger(text: tr("按需服务", "On-demand service"), onDemand: true)) }
    if dict["LaunchEvents"] != nil { result.append(StartupTrigger(text: tr("系统事件", "System events"))) }
    return result
  }
}

struct StartupItem: Identifiable {
  let label: String
  let scope: StartupScope
  let domain: String
  let file: URL?
  let executable: String?
  let name: String
  let vendor: String
  let purpose: String
  let impact: String
  let evidence: String
  let triggers: [StartupTrigger]
  let enabled: StartupEnabled
  let run: StartupRunState
  let controllable: Bool
  var id: String { domain + "/" + label + "/" + (file?.path ?? "") }
  var hasAutomaticTrigger: Bool { triggers.contains { !$0.onDemand } }
  var when: String {
    if !triggers.isEmpty { return triggers.map(\.text).joined(separator: " · ") }
    return tr("触发条件未确认；不能断定自动启动", "Triggers unverified; not necessarily automatic")
  }
  var searchable: String { [label, name, vendor, purpose, scope.title, executable ?? "", when].joined(separator: " ") }
}
struct StartupInventory {
  let items: [StartupItem]
  let skipped: Int
  let guiReadable: Bool
  let systemReadable: Bool
  let eligibilityReadable: Bool
}
struct StartupCommandResult { let success: Bool; let text: String }

enum StartupReader {
  static func command(_ arguments: [String]) -> StartupCommandResult {
    guard let result = LocalCommand.run("/bin/launchctl", arguments, timeout: 5, outputLimit: 16 * 1024 * 1024)
      else { return StartupCommandResult(success: false, text: "") }
    return StartupCommandResult(success: result.status == 0, text: String(decoding: result.data, as: UTF8.self))
  }
  static func registrationVerified(label: String, runtime: [String: Int]?, registeredPathMatches: () -> Bool) -> Bool {
    guard let runtime else { return false }
    return runtime[label] == nil || registeredPathMatches()
  }
  static func parseServices(_ text: String) -> [String: Int]? {
    var inside = false
    var result = [String: Int]()
    for raw in text.split(separator: "\n") {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if !inside {
        if line == "services = {" { inside = true }
        continue
      }
      if line == "}" { return result }
      let parts = line.split(whereSeparator: \.isWhitespace)
      guard parts.count == 3, let pid = Int(parts[0]), pid >= 0 else { continue }
      let label = String(parts[2])
      guard !label.hasPrefix("application.") else { continue } // Ordinary open applications are not proof of login items.
      result[label] = pid
    }
    return nil
  }
  static func parseDisabled(_ text: String) -> [String: Bool]? {
    var inside = false
    var result = [String: Bool]()
    for raw in text.split(separator: "\n") {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if !inside {
        if line == "disabled services = {" { inside = true }
        continue
      }
      if line == "}" { return result }
      let parts = line.components(separatedBy: " => ")
      guard parts.count == 2, parts[0].hasPrefix("\""), parts[0].hasSuffix("\"") else { continue }
      let label = String(parts[0].dropFirst().dropLast())
      switch parts[1] { case "disabled", "true": result[label] = true; case "enabled", "false": result[label] = false; default: break }
    }
    return nil
  }
  static func state(_ label: String, plist: [String: Any]?, map: [String: Bool]?) -> StartupEnabled {
    guard let map else { return .unknown }
    if let value = map[label] { return value ? .disabled : .enabled }
    if plist?["Disabled"] as? Bool == true { return .disabled }
    return plist != nil ? .defaultNotDisabled : .unknown
  }
  static func run(_ label: String, map: [String: Int]?) -> StartupRunState {
    guard let map else { return .unknown }
    guard let pid = map[label] else { return .notRegistered }
    return pid > 0 ? .running(pid) : .waiting
  }
  static func plist(_ url: URL) -> [String: Any]? {
    var s = stat()
    guard lstat(url.path, &s) == 0, s.st_mode & S_IFMT == S_IFREG,
      s.st_size >= 0, s.st_size <= 2_000_000,
      let data = try? Data(contentsOf: url, options: .mappedIfSafe),
      let value = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
      let label = value["Label"] as? String, !label.isEmpty, label.count <= 512
    else { return nil }
    return value
  }
  static func program(_ dict: [String: Any]) -> String? {
    (dict["Program"] as? String) ?? (dict["ProgramArguments"] as? [String])?.first
      ?? (dict["BundleProgram"] as? String)
  }
  static func bundle(_ executable: String?) -> URL? {
    guard let executable, executable.hasPrefix("/") else { return nil }
    var path = URL(fileURLWithPath: executable)
    for _ in 0..<32 {
      if path.pathExtension.lowercased() == "app" { return path }
      let next = path.deletingLastPathComponent()
      if next == path { break }
      path = next
    }
    return nil
  }
  static func describe(_ label: String, executable: String?, scope: StartupScope) -> (String,String,String,String,String) {
    let app = bundle(executable)
    let info = app.flatMap { Bundle(url: $0)?.infoDictionary }
    let appName = (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String)
      ?? app?.deletingPathExtension().lastPathComponent
    let lower = label.lowercased()
    // These are attributed from label namespaces, not asserted as verified code signing identities.
    let catalog: [(String, String, String, String, String)] = [
      ("com.google.googleupdater.", "Google Updater", "Google", tr("检查 Google 软件更新", "Checks Google software updates"), tr("可能停止自动更新及安全补丁", "May stop automatic updates and security patches")),
      ("com.google.keystone.", "Google Keystone", "Google", tr("Google 旧版更新服务", "Legacy Google update service"), tr("可能影响自动更新", "May affect automatic updates")),
      ("com.microsoft.autoupdate", "Microsoft AutoUpdate", "Microsoft", tr("检查 Microsoft 软件更新", "Checks Microsoft app updates"), tr("可能影响更新", "May affect updates")),
      ("com.adobe.", "Adobe", "Adobe", tr("Adobe 后台组件（用途未验证）", "Adobe background component (purpose unverified)"), tr("可能影响软件功能", "May affect app features")),
      ("com.docker.", "Docker", "Docker", tr("容器开发后台组件", "Container development background component"), tr("可能影响容器或开发环境", "May affect containers or development")),
      ("homebrew.mxcl.", "Homebrew", "Homebrew", tr("Homebrew 管理的服务", "Homebrew-managed service"), tr("可能影响数据库或开发服务", "May affect database or development services")),
      ("com.oray.", "向日葵 / AweSun", "Oray", tr("远程访问相关组件", "Remote-access component"), tr("可能中断远程访问", "May interrupt remote access")),
      ("com.youqu.todesk.", "ToDesk", "ToDesk", tr("远程访问相关组件", "Remote-access component"), tr("可能中断远程访问", "May interrupt remote access")),
      ("com.surfshark.", "Surfshark", "Surfshark", tr("VPN 后台组件", "VPN background component"), tr("可能影响网络连接", "May affect connectivity")),
      ("io.tailscale.", "Tailscale", "Tailscale", tr("网络隧道相关服务", "Network tunnel component"), tr("可能影响远程网络", "May affect remote networking")),
      ("com.citrolabs.", "Ego", "Citro Labs", tr("Ego 后台组件（用途未验证）", "Ego background component (purpose unverified)"), tr("可能影响软件功能", "May affect app features"))
    ]
    if let entry = catalog.first(where: { lower.hasPrefix($0.0) }) {
      return (appName ?? entry.1, entry.2, entry.3, entry.4, tr("名称/用途由已知标签前缀推断，未经签名确认", "Name/purpose inferred from known label prefix, not signature verified"))
    }
    if scope == .appleAgent || scope == .appleDaemon {
      return (appName ?? tr("Apple 系统组件", "Apple system component"), "Apple",
        tr("macOS 系统服务，具体职责未验证", "macOS system service; exact purpose unverified"),
        tr("系统保护：关闭可能影响 macOS", "Protected: disabling may affect macOS"),
        tr("来源：系统 LaunchAgents/LaunchDaemons 目录", "Source: system LaunchAgents/LaunchDaemons directory"))
    }
    return (appName ?? executable.map { URL(fileURLWithPath: $0).lastPathComponent } ?? label,
      tr("厂商未知", "Vendor unknown"), tr("用途未知", "Purpose unknown"),
      tr("关闭影响未知，不提供直接关闭", "Impact unknown; direct disabling unavailable"),
      appName != nil ? tr("名称来自应用包元数据；厂商/用途未验证", "Name from app bundle metadata; vendor/purpose unverified") :
        tr("名称来自程序或服务标签；用途未验证", "Name from executable/service label; purpose unverified"))
  }

  // The scope of direct controls is deliberately narrow. Require a known noncritical updater
  // with exact path, safe argument form, stable file ownership, and Apple-anchored vendor signature.
  static func googleUpdaterPolicy(label: String, file: URL, scope: StartupScope, root: URL,
    plist: [String: Any], signature: (URL) -> Bool) -> Bool {
    guard scope == .userAgent, label == "com.google.GoogleUpdater.wake",
      file == root.appendingPathComponent(label + ".plist"), plist["Label"] as? String == label,
      plist["Program"] == nil, plist["BundleProgram"] == nil,
      Set(plist.keys).isSubset(of: ["Label", "ProgramArguments", "Disabled", "StartInterval", "RunAtLoad", "AbandonProcessGroup", "AssociatedBundleIdentifiers", "LimitLoadToSessionType"]),
      (plist["AssociatedBundleIdentifiers"] == nil || plist["AssociatedBundleIdentifiers"] as? [String] == ["com.google.GoogleUpdater"]),
      (plist["LimitLoadToSessionType"] == nil || plist["LimitLoadToSessionType"] as? String == "Aqua"),
      let args = plist["ProgramArguments"] as? [String],
      args.count >= 2, args.count <= 4,
      args[1] == "--wake-all",
      args.dropFirst(2).allSatisfy({ $0 == "--enable-logging" || $0 == "--vmodule=*/components/update_client/*=2,*/chrome/enterprise_companion/*=2,*/chrome/updater/*=2" })
    else { return false }
    let home = root.deletingLastPathComponent().deletingLastPathComponent()
    let updater = home.appendingPathComponent("Library/Application Support/Google/GoogleUpdater/Current/GoogleUpdater.app")
    guard args[0] == updater.appendingPathComponent("Contents/MacOS/GoogleUpdater").path else { return false }
    let real = updater.resolvingSymlinksInPath()
    let approved = home.appendingPathComponent("Library/Application Support/Google/GoogleUpdater").resolvingSymlinksInPath()
    guard real.path.hasPrefix(approved.path + "/"), real.lastPathComponent == "GoogleUpdater.app" else { return false }
    return signature(updater)
  }
  static func validGoogleSignature(_ app: URL) -> Bool {
    var code: SecStaticCode?
    var requirement: SecRequirement?
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
      SecRequirementCreateWithString("anchor apple generic and identifier \"com.google.GoogleUpdater\" and certificate leaf[subject.OU] = \"EQHXZ8M8AV\"" as CFString, [], &requirement) == errSecSuccess,
      let requirement else { return false }
    return SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
  }
  static func safeOwner(_ file: URL) -> Bool {
    var s = stat()
    guard file.resolvingSymlinksInPath().path == file.path,
      lstat(file.path, &s) == 0, s.st_mode & S_IFMT == S_IFREG,
      s.st_uid == getuid(), s.st_mode & 0o022 == 0 else { return false }
    return true
  }
  static func inventory() -> StartupInventory {
    let gui = "gui/\(getuid())", system = "system"
    let g = command(["print", gui]), s = command(["print", system])
    let gd = command(["print-disabled", gui]), sd = command(["print-disabled", system])
    let guiServices = g.success ? parseServices(g.text) : nil, sysServices = s.success ? parseServices(s.text) : nil
    let guiDisabled = gd.success ? parseDisabled(gd.text) : nil, sysDisabled = sd.success ? parseDisabled(sd.text) : nil
    let home = FileManager.default.homeDirectoryForCurrentUser
    let userRoot = home.appendingPathComponent("Library/LaunchAgents")
    let paths: [(URL, StartupScope, String)] = [
      (userRoot, .userAgent, gui),
      (URL(fileURLWithPath: "/Library/LaunchAgents"), .globalAgent, gui),
      (URL(fileURLWithPath: "/System/Library/LaunchAgents"), .appleAgent, gui),
      (URL(fileURLWithPath: "/Library/LaunchDaemons"), .globalDaemon, system),
      (URL(fileURLWithPath: "/System/Library/LaunchDaemons"), .appleDaemon, system)
    ]
    var items: [StartupItem] = [], skipped = 0
    var seen = Set<String>()
    for (dir, scope, domain) in paths {
      guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
        skipped += 1; continue
      }
      for file in files where file.pathExtension == "plist" {
        guard let p = plist(file), let label = p["Label"] as? String else { skipped += 1; continue }
        let exec = program(p)
        let desc = describe(label, executable: exec, scope: scope)
        let map = domain == system ? sysDisabled : guiDisabled
        let runtime = domain == system ? sysServices : guiServices
        let control = map != nil && safeOwner(file) && googleUpdaterPolicy(label: label, file: file, scope: scope,
          root: userRoot, plist: p, signature: validGoogleSignature) &&
          registrationVerified(label: label, runtime: runtime, registeredPathMatches: { registeredPathMatches(domain: domain, label: label, file: file) })
        items.append(StartupItem(label: label, scope: scope, domain: domain, file: file, executable: exec,
          name: desc.0, vendor: desc.1, purpose: desc.2, impact: desc.3, evidence: control ? tr("Google 代码签名及启动配置已验证", "Google signature and launch configuration verified") : desc.4,
          triggers: StartupTrigger.parse(p), enabled: state(label, plist: p, map: map), run: run(label, map: runtime), controllable: control))
        seen.insert(domain + "/" + label)
      }
    }
    for (domain, services, disabled) in [(gui, guiServices, guiDisabled), (system, sysServices, sysDisabled)] {
      let labels = Set(services?.keys.map { $0 } ?? []).union(disabled?.keys.map { $0 } ?? [])
      for label in labels where !label.hasPrefix("application.") && !seen.contains(domain + "/" + label) {
        let desc = describe(label, executable: nil, scope: .registeredOnly)
        items.append(StartupItem(label: label, scope: .registeredOnly, domain: domain, file: nil, executable: nil,
          name: desc.0, vendor: desc.1, purpose: desc.2, impact: desc.3, evidence: tr("仅 launchctl 注册/状态记录；来源和自动启动条件未知", "Launchctl registration/status only; source and startup triggers unknown"),
          triggers: [], enabled: state(label, plist: nil, map: disabled), run: run(label, map: services), controllable: false))
      }
    }
    // A duplicate label in the same domain is ambiguous; do not allow toggling either.
    var counts: [String:Int] = [:]
    for item in items { counts[item.domain + "/" + item.label, default: 0] += 1 }
    items = items.map { item in
      guard item.controllable && counts[item.domain + "/" + item.label] != 1 else { return item }
      return StartupItem(label: item.label, scope: item.scope, domain: item.domain, file: item.file, executable: item.executable,
        name: item.name, vendor: item.vendor, purpose: item.purpose, impact: item.impact, evidence: tr("重复服务标签，无法安全判断", "Duplicate label; identity ambiguous"),
        triggers: item.triggers, enabled: item.enabled, run: item.run, controllable: false)
    }
    items.sort {
      if $0.controllable != $1.controllable { return $0.controllable }
      if $0.scope == .userAgent && $1.scope != .userAgent { return true }
      if $0.scope != .userAgent && $1.scope == .userAgent { return false }
      if $0.scope.rawValue != $1.scope.rawValue { return $0.scope.rawValue < $1.scope.rawValue }
      return $0.label < $1.label
    }
    return StartupInventory(items: items, skipped: skipped, guiReadable: guiServices != nil,
      systemReadable: sysServices != nil, eligibilityReadable: guiDisabled != nil && sysDisabled != nil)
  }
  static func registeredPathMatches(domain: String, label: String, file: URL) -> Bool {
    let result = command(["print", domain + "/" + label])
    guard result.success else { return false }
    let paths = result.text.split(separator: "\n").compactMap { raw -> String? in
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      return line.hasPrefix("path = ") ? String(line.dropFirst("path = ".count)) : nil
    }
    return paths.first == file.path
  }
  // Injection point for a disposable command fixture. Production calls only after full inventory revalidation.
  static func verifiedChange(domain: String, label: String, disabled: Bool,
    runner: ([String]) -> StartupCommandResult) -> Bool {
    guard domain == "gui/\(getuid())", label == "com.google.GoogleUpdater.wake" else { return false }
    let result = runner([disabled ? "disable" : "enable", domain + "/" + label])
    guard result.success else { return false }
    let check = runner(["print-disabled", domain])
    guard check.success, let values = parseDisabled(check.text) else { return false }
    return disabled ? values[label] == true : values[label] == false
  }
  static func setDisabled(_ item: StartupItem, disabled: Bool) -> Bool {
    // Re-read and verify exact identity immediately before any requested change.
    guard let fresh = inventory().items.first(where: { $0.id == item.id }), fresh.controllable,
      fresh.domain == "gui/\(getuid())", fresh.enabled != .unknown,
      fresh.enabled == item.enabled, item.controllable else { return false }
    return verifiedChange(domain: fresh.domain, label: fresh.label, disabled: disabled, runner: command)
  }
}

extension StartupInventory {
  static var fixture: StartupInventory {
    let rows = [
      StartupItem(label: "com.example.updater", scope: .userAgent, domain: "gui/501", file: URL(fileURLWithPath: "/Example/LaunchAgents/updater.plist"),
        executable: "/Example/Updater.app", name: tr("示例更新器", "Sample Updater"), vendor: "Example",
        purpose: tr("检查软件更新", "Checks for software updates"), impact: tr("可能错过更新", "May miss updates"), evidence: tr("示例数据", "Fixture only"),
        triggers: [StartupTrigger(text: tr("每小时", "Every hour"))], enabled: .disabled, run: .notRegistered, controllable: true),
      StartupItem(label: "com.example.network", scope: .userAgent, domain: "gui/501", file: nil, executable: nil, name: tr("示例网络服务", "Sample Network"),
        vendor: "Example", purpose: tr("维护网络连接", "Maintains connectivity"), impact: tr("可能中断网络", "May interrupt networking"), evidence: tr("示例数据", "Fixture only"),
        triggers: [StartupTrigger(text: tr("载入时启动", "On load"))], enabled: .enabled, run: .running(1234), controllable: false),
      StartupItem(label: "com.example.helper", scope: .globalAgent, domain: "gui/501", file: nil, executable: nil, name: tr("示例后台助手", "Sample Background Helper"),
        vendor: "Example", purpose: tr("提供后台服务", "Provides background services"), impact: tr("可能影响相关应用", "May affect app functionality"), evidence: tr("示例数据", "Fixture only"),
        triggers: [StartupTrigger(text: tr("按需服务", "On demand"), onDemand: true)], enabled: .defaultNotDisabled, run: .waiting, controllable: false),
      StartupItem(label: "com.example.daemon", scope: .globalDaemon, domain: "system", file: nil, executable: nil, name: tr("示例定时服务", "Sample Scheduled Service"),
        vendor: "Example", purpose: tr("后台定时服务", "Scheduled background work"), impact: tr("用途需进一步确认", "Impact needs verification"), evidence: tr("示例数据", "Fixture only"),
        triggers: [StartupTrigger(text: tr("日历定时", "Calendar schedule"))], enabled: .unknown, run: .unknown, controllable: false)
    ]
    return StartupInventory(items: rows, skipped: 0, guiReadable: true, systemReadable: true, eligibilityReadable: true)
  }
}

@MainActor final class StartupModel: ObservableObject {
  @Published private(set) var inventory: StartupInventory?
  @Published private(set) var scanning = false
  @Published private(set) var message = ""
  private var task: Task<Void, Never>?
  let fixture: Bool
  init(fixture: Bool = false) {
    self.fixture = fixture
    if fixture { inventory = .fixture }
  }
  func refresh() {
    guard !fixture, !scanning else { return }
    scanning = true
    task = Task.detached(priority: .utility) { [weak self] in
      let result = StartupReader.inventory()
      await MainActor.run { [weak self] in self?.inventory = result; self?.scanning = false; self?.task = nil }
    }
  }
  func apply(_ item: StartupItem, disabled: Bool) {
    guard !fixture, !scanning && item.controllable else { return }
    scanning = true; message = ""
    task = Task.detached(priority: .utility) { [weak self] in
      let ok = StartupReader.setDisabled(item, disabled: disabled)
      let result = StartupReader.inventory()
      await MainActor.run { [weak self] in
        self?.inventory = result; self?.scanning = false; self?.task = nil
        self?.message = ok ? tr("设置已核实；未退出当前进程。", "Setting verified; no running process was stopped.") :
          tr("无法核实设置，请检查系统设置与服务状态。", "Setting could not be verified; check System Settings and service status.")
      }
    }
  }
}
