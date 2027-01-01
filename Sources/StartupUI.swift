import SwiftUI

private struct StartupRowView: View {
  let item: StartupItem
  let busy: Bool
  var ask: (StartupItem, Bool) -> Void
  @State private var details = false
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: item.controllable ? "checkmark.shield" : (item.scope.systemProtected ? "lock.shield" : "gearshape"))
          .font(.system(size: 18)).foregroundColor(item.controllable ? mint : muted)
          .frame(width: 24)
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 7) {
            Text(item.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Text(item.vendor).font(.caption2).foregroundColor(muted).lineLimit(1)
          }
          Text(item.purpose).font(.caption).foregroundColor(muted).lineLimit(1)
          Text(tr("何时：", "When: ") + item.when).font(.caption2).foregroundColor(muted).lineLimit(1).help(item.when)
          Text(tr("关闭影响：", "If disabled: ") + item.impact).font(.caption2).foregroundColor(muted).lineLimit(1).help(item.impact)
        }.frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .leading, spacing: 5) {
          Text(item.enabled.title).font(.caption.weight(.semibold))
            .foregroundColor(item.enabled == .disabled ? ThemeColors.warning : (item.enabled == .enabled ? mint : muted))
          Text(item.run.title).font(.caption2).foregroundColor(muted)
          Text(item.scope.title).font(.caption2).foregroundColor(muted).lineLimit(1)
        }.frame(width: 142, alignment: .leading)
        VStack(alignment: .trailing, spacing: 5) {
          if item.controllable && item.enabled != .unknown {
            Button(item.enabled == .disabled ? tr("启用", "Enable") : tr("关闭", "Disable")) {
              ask(item, item.enabled != .disabled)
            }.buttonStyle(.borderedProminent).tint(item.enabled == .disabled ? mint : ThemeColors.warning).disabled(busy)
          } else {
            Text(item.scope == .appleAgent || item.scope == .appleDaemon ? tr("系统保护", "System protected") : tr("仅查看", "Read-only"))
              .font(.caption2).foregroundColor(muted)
          }
          Button {
            details.toggle()
          } label: {
            Label(tr("技术详情", "Details"), systemImage: details ? "chevron.up" : "chevron.down").font(.caption2)
          }.buttonStyle(.plain)
        }.frame(width: 108, alignment: .trailing)
      }
      if details {
        VStack(alignment: .leading, spacing: 5) {
          Text(item.evidence).font(.caption).foregroundColor(muted)
          Text(tr("服务标签：", "Label: ") + item.label).font(.caption2).textSelection(.enabled)
          Text(tr("域：", "Domain: ") + item.domain).font(.caption2).textSelection(.enabled)
          if let file = item.file { Text(file.path).font(.caption2).textSelection(.enabled) }
          if let executable = item.executable { Text(tr("程序：", "Executable: ") + executable).font(.caption2).textSelection(.enabled) }
          if case let .running(pid) = item.run { Text("PID \(pid)").code(11) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(8).background(ThemeColors.overlay.opacity(0.035), in: RoundedRectangle(cornerRadius: 6))
      }
    }.padding(10).card()
  }
}
struct StartupView: View {
  @StateObject private var model: StartupModel
  init(fixture: Bool = false) { _model = StateObject(wrappedValue: StartupModel(fixture: fixture)) }
  @State private var scope: StartupScope?
  @State private var showAll = false
  @State private var hideApple = false
  @State private var query = ""
  @State private var target: StartupItem?
  @State private var targetDisabled = false
  @State private var confirm = false
  private var visible: [StartupItem] {
    (model.inventory?.items ?? []).filter { item in
      if let scope, item.scope != scope { return false }
      let system = item.scope == .appleAgent || item.scope == .appleDaemon || item.label.hasPrefix("com.apple.")
      if !showAll && (system || !item.hasAutomaticTrigger) { return false }
      if showAll && hideApple && system { return false }
      return query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || item.searchable.localizedCaseInsensitiveContains(query)
    }
  }
  func openLoginItems() {
    guard !model.fixture else { return }
    if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"),
      NSWorkspace.shared.open(url) { return }
    if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") {
      NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Label(tr("启动与后台服务", "Startup & background services"), systemImage: "power.circle.fill")
            .font(.title2.bold()).foregroundColor(mint)
          Text(tr("配置启动方式与现在是否运行是两回事。不会结束正在运行的任务。", "Configured triggers and current runtime are separate. Running processes are not stopped."))
            .font(.caption).foregroundColor(muted)
        }
        Spacer()
        if model.scanning { ProgressView().controlSize(.small) }
        Button(tr("重新读取", "Refresh")) { model.refresh() }.disabled(model.scanning)
      }
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text(tr("登录项（登录时打开） · 后台登录项（允许在后台运行）", "Login Items (open at login) · Background Items (allowed in background)")).font(.caption.weight(.semibold))
          Text(tr("macOS 不提供可供第三方应用完整读取/修改这些注册项的公开接口，请在系统设置 → 通用 → 登录项与扩展中查看、开关。", "macOS does not provide a public API for complete third-party enumeration/control. View and manage in System Settings → General → Login Items & Extensions.")).font(.caption2).foregroundColor(muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer()
        Button(tr("打开登录项设置", "Open Login Items")) { openLoginItems() }
          .buttonStyle(.borderedProminent).tint(mint)
      }.padding(10).card()
      HStack(spacing: 8) {
        Picker("", selection: $scope) {
          Text(tr("全部机制", "All mechanisms")).tag(StartupScope?.none)
          ForEach(StartupScope.allCases) { s in Text(s.title).tag(Optional(s)) }
        }.labelsHidden().frame(width: 168).onChange(of: scope) { selected in if selected != nil { showAll = true } }
        Toggle(tr("全部记录", "All records"), isOn: $showAll).toggleStyle(.checkbox).font(.caption)
          .help(tr("展开系统和仅按需运行的记录；不代表都开机自启。", "Include protected system and on-demand registrations, not all auto-start."))
        if showAll { Toggle(tr("隐藏系统项", "Hide system items"), isOn: $hideApple).toggleStyle(.checkbox).font(.caption) }
        TextField(tr("搜索名称或用途", "Search names or purposes"), text: $query).textFieldStyle(.roundedBorder)
        Text(tr("显示 \(visible.count) / \(model.inventory?.items.count ?? 0) 项", "\(visible.count) / \(model.inventory?.items.count ?? 0) records")).code(10).foregroundColor(muted)
      }
      Text(showAll ? tr("全部记录包括按需服务，并不都是开机自启。", "All records include on-demand services; not all start at boot.") : tr("默认仅看第三方有明确启动条件的项目。", "Showing third-party items with known startup triggers."))
        .font(.caption2).foregroundColor(muted)
      if !model.message.isEmpty { Text(model.message).font(.caption).foregroundColor(ThemeColors.warning) }
      if model.inventory == nil && model.scanning {
        VStack { ProgressView(); Text(tr("正在读取启动配置…", "Reading startup configuration…")).foregroundColor(muted) }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: 6) {
            ForEach(visible) { item in
              StartupRowView(item: item, busy: model.scanning) { selected, disabled in
                target = selected; targetDisabled = disabled; confirm = true
              }
            }
            if visible.isEmpty { Text(tr("没有符合筛选条件的记录", "No matching entries")).foregroundColor(muted).padding() }
          }
        }
      }
      if let report = model.inventory {
        Text(tr("已读取标准 LaunchAgent/Daemon 目录、launchctl 注册/禁用记录；跳过/无法读取 \(report.skipped) 项。",
                "Standard LaunchAgent/Daemon directories and launchctl registration/disabled records read; \(report.skipped) skipped/unreadable."))
          .font(.caption2).foregroundColor(muted)
        if !report.guiReadable || !report.systemReadable || !report.eligibilityReadable {
          Text(tr("部分 launchctl 状态不可读，已标为未知；不保证覆盖隐藏注册项或其他定时机制。", "Some launchctl states are unreadable and marked unknown; hidden registrations and other schedules may not be covered."))
            .font(.caption2).foregroundColor(ThemeColors.warning)
        } else {
          Text(tr("未知注册项不代表开机自启。系统、网络、远程访问、开发和用途不明的服务只读；仅验证的非关键用户级更新服务允许可逆开关。", "Unknown registration does not mean auto-start. System, network, remote access, development and unknown services are read-only; only verified noncritical user updaters allow reversible changes."))
            .font(.caption2).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
        }
      }
    }.padding(12).onAppear { if model.inventory == nil { model.refresh() } }
      .confirmationDialog(targetDisabled ? tr("关闭下次启动？", "Disable future startup?") : tr("启用下次启动？", "Enable future startup?"), isPresented: $confirm, titleVisibility: .visible) {
        Button(targetDisabled ? tr("关闭自动启动", "Disable auto-start") : tr("启用自动启动", "Enable auto-start"), role: targetDisabled ? .destructive : nil) {
          if let target { model.apply(target, disabled: targetDisabled) }
          target = nil
        }
        Button(tr("取消", "Cancel"), role: .cancel) { target = nil }
      } message: {
        Text((target.map { $0.name + " · " + $0.impact } ?? "") + "\n" + tr("仅改变未来的 launchctl 启用状态，不会删除文件、退出进程或立即启动应用。可再次切换恢复。", "Changes only future launchctl enablement. Does not delete files, quit processes or launch the app now; reversible using the opposite control."))
      }
  }
}
