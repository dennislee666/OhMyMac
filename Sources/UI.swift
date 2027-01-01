import SwiftUI
import Combine

let mint = ThemeColors.mint
let colors = [mint, ThemeColors.blue, ThemeColors.purple]
var titles: [String] { ["CPU", "GPU", tr("内存", "Memory")] }
let symbols = ["cpu", "display", "memorychip"]
let muted = ThemeColors.muted
let panelColor = ThemeColors.panel
extension View {
  func card() -> some View {
    background(ThemeColors.card, in: RoundedRectangle(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).stroke(ThemeColors.cardBorder))
  }
  func code(_ size: CGFloat = 12) -> some View {
    font(.system(size: size, weight: .medium, design: .monospaced))
  }
}
enum PreviewEntry { case diagnose, optimize, cleanup, diskAnalysis, health }

struct ProcessList: View {
  @ObservedObject var model: Monitor
  let compact: Bool
  @Binding var tab: Int
  @State private var search = ""
  @State private var key = 2
  @State private var descending = true
  @State private var selected: String?
  @State private var pending: TaskRow?
  @State private var force = false
  @State private var notice = ""
  private let capacity = MachineCapacity.current
  var rows: [TaskRow] {
    model.tasks.filter {
      search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
        || String($0.pid).contains(search)
    }.sorted {
      $0.precedes($1, key: key, descending: descending, capacity: compact ? nil : capacity)
    }
  }
  func canRequestQuit(_ row: TaskRow) -> Bool {
    guard let app = NSRunningApplication(processIdentifier: row.pid), !app.isTerminated else { return false }
    return ManualQuitPolicy.eligible(owned: row.allowed, regular: app.activationPolicy == .regular,
      bundle: app.bundleIdentifier, path: app.bundleURL?.standardizedFileURL.path)
  }
  func stop(_ row: TaskRow) {
    guard canRequestQuit(row), sameProcess(row.pid, row.born) != 0,
      let app = NSRunningApplication(processIdentifier: row.pid), !app.isTerminated,
      canRequestQuit(row), sameProcess(row.pid, row.born) != 0 else {
      notice = tr("程序已变化或不是可退出的普通应用", "App changed or is not a normal user app")
      return
    }
    let ok = force ? app.forceTerminate() : app.terminate()
    notice =
      ok
      ? tr("已发送退出请求 · \(row.name)", "Quit requested · \(row.name)")
      : tr("请求失败，可能没有权限", "Request failed. Check permissions.")
  }
  var body: some View {
    let ordered = rows
    let scales =
      compact ? (0..<3).map { i in max(1, ordered.compactMap { $0.metric(i) }.max() ?? 0) } : []
    let target = model.tasks.first { $0.id == selected }
    VStack(spacing: 8) {
      HStack {
        Text(compact ? tr("资源占用排行", "Top processes") : tr("运行中的进程", "Running processes")).font(
          .headline)
        Text("\(model.tasks.count)").code().foregroundColor(muted)
        if compact && !model.warning.isEmpty { Text(model.warning).font(.caption).foregroundColor(ThemeColors.warning) }
        Spacer()
        if compact {
          Button(tr("全部程序  →", "All processes  →")) { tab = 1 }.buttonStyle(.plain).foregroundColor(
            mint)
        } else {
          TextField(tr("搜索名称或 PID", "Search by name or PID"), text: $search).frame(width: 220)
            .onChange(of: search) { _ in
              selected = nil
            }
        }
      }
      HStack {
        Text(tr("进程名称", "Process")).frame(maxWidth: .infinity, alignment: .leading)
        Text("PID").frame(width: 74, alignment: .trailing).help(tr("系统进程编号", "System process number"))
        ForEach(0..<3) { i in
          Button {
            if key == i {
              descending.toggle()
            } else {
              key = i
              descending = true
            }
          } label: {
            Text(
              (compact
                ? titles[i]
                : [
                  tr("CPU · 整机", "CPU · Total"), tr("GPU · 整机", "GPU · Total"),
                  tr("内存 · 物理总量", "Memory · Total RAM"),
                ][i])
                + (key == i ? (descending ? " ↓" : " ↑") : " ↕")
            )
            .foregroundColor(key == i ? colors[i] : muted).frame(
              width: compact ? 148 : ShareMeter.width(i), alignment: compact ? .trailing : .center
            )
            .contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
      }.font(.caption).foregroundColor(muted).padding(.horizontal, 12)
      Divider()
      ScrollView {
        LazyVStack(spacing: 2) {
          ForEach(Array(ordered.prefix(compact ? 5 : Int.max))) { row in
            HStack {
              Image(
                nsImage: NSRunningApplication(processIdentifier: row.pid)?.icon ?? NSImage(
                  systemSymbolName: "terminal", accessibilityDescription: nil)!
              )
              .resizable().frame(width: 20, height: 20)
              Text(row.name).lineLimit(1).truncationMode(.middle).frame(
                maxWidth: .infinity, alignment: .leading)
              Text(String(row.pid)).code().foregroundColor(muted).frame(
                width: 74, alignment: .trailing)
              ForEach(0..<3) { i in
                if compact {
                  ProcessMeter(row: row, index: i, scale: scales[i], active: key == i)
                } else {
                  ShareMeter(row: row, index: i, capacity: capacity)
                }
              }
            }.padding(.horizontal, 12).frame(height: 33)
              .background(
                selected == row.id ? mint.opacity(0.14) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7)
              )
              .contentShape(Rectangle()).onTapGesture {
                if compact {
                  tab = 1
                } else {
                  selected = row.id
                  notice = ""
                }
              }
          }
        }
      }.frame(minHeight: 84, maxHeight: compact ? 173 : .infinity)
      HStack {
        if compact {
          Spacer()
          Text(
            tr(
              "CPU 按单核计算；进程 GPU 无可靠读数；内存为当前占用",
              "CPU per core · process GPU unavailable · RAM is resident memory"))
        } else {
          Text(
            tr(
              "后台与系统进程只读 · CPU 按 \(capacity.threads) 个逻辑核心合计  ·  内存为 RSS / \(size(capacity.bytes))",
              "Background/system jobs read-only · CPU across \(capacity.threads) cores  ·  RSS / \(size(capacity.bytes))"))
          Spacer()
        }
      }.font(.caption).foregroundColor(muted)
      if !compact {
        Divider()
        HStack {
          Text(
            notice.isEmpty
              ? (target.map {
                $0.name + "  ·  PID \($0.pid)" + (canRequestQuit($0) ? "" : tr("  ·  只读", "  ·  Read only"))
              }
                ?? tr("选择一个进程", "Select a process")) : notice
          ).lineLimit(1)
          Spacer()
          Group {
            Button(tr("请求退出", "Quit")) {
              force = false
              pending = target
            }
            Button(tr("强制退出", "Force Quit")) {
              force = true
              pending = target
            }.foregroundColor(ThemeColors.danger)
          }.disabled(target.map { !canRequestQuit($0) } ?? true)
        }
      }
    }.padding(15).card()
      .alert(
        force ? tr("确认强制退出？", "Force quit this process?") : tr("确认请求退出？", "Request quit?"),
        isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
        presenting: pending
      ) { row in
        Button(tr("取消", "Cancel"), role: .cancel) {}
        Button(force ? tr("强制退出", "Force Quit") : tr("请求退出", "Quit"), role: .destructive) {
          stop(row)
        }
      } message: { row in
        Text(
          tr(
            "\(row.name) · PID \(row.pid)\n未保存的数据可能丢失。",
            "\(row.name) · PID \(row.pid)\nUnsaved changes may be lost."))
      }

  }
}

private struct CleanupRow: View {
  let item: Candidate
  @Binding var checked: Bool
  let locked: Bool
  let hover: (Bool) -> Void
  var tint: Color {
    switch item.kind {
    case .downloads, .largeFiles: return colors[1]
    case .cache: return mint
    case .apps: return colors[2]
    case .attachments: return ThemeColors.warning
    case .trash: return ThemeColors.pink
    }
  }
  var body: some View {
    HStack(spacing: 12) {
      Toggle("", isOn: $checked).labelsHidden().disabled(locked)
        .accessibilityLabel(tr("选择 ", "Select ") + item.url.lastPathComponent)
      Label(item.source, systemImage: item.kind.icon).font(.caption.weight(.medium))
        .foregroundColor(tint).frame(width: 86, height: 24).background(
          tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 6))
      VStack(alignment: .leading, spacing: 4) {
        Text(item.url.lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
        Text(item.id).font(.caption).foregroundColor(muted).lineLimit(1).truncationMode(.middle)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Text(item.note).foregroundColor(muted).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.8).frame(
        width: 182, alignment: .leading)
      Text(size(item.bytes)).code().frame(width: 92, alignment: .trailing)
      Button {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
      } label: {
        Image(systemName: "magnifyingglass")
      }.help(tr("在访达中显示", "Show in Finder"))
    }.padding(.horizontal, 14).frame(height: 60)
      .background(checked ? mint.opacity(0.07) : .clear)
      .contentShape(Rectangle()).onHover(perform: hover).help(item.tip)
  }
}
struct CleanupView: View {
  @ObservedObject var cleaner: Cleaner
  @ObservedObject var model: Monitor
  @State private var kind: Kind?
  @State private var hovered: Candidate?
  @State private var confirm = false
  @State private var showDetails = false
  @ObservedObject var attribution: StorageAttributionModel
  var filtered: [Candidate] { cleaner.items.filter { kind == nil || $0.kind == kind } }
  func category(_ k: Kind?) -> some View {
    let group = cleaner.items.filter { k == nil || $0.kind == k }
    return Button {
      kind = k
      cleaner.selected = []
      hovered = nil
    } label: {
      VStack(alignment: .leading, spacing: 9) {
        Label(k?.title ?? tr("本机建议", "This Mac"), systemImage: k?.icon ?? "desktopcomputer")
          .font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.65)
        Text(size(group.reduce(0) { $0 + $1.bytes })).code(15).lineLimit(1).minimumScaleFactor(0.8)
      }.frame(maxWidth: .infinity, alignment: .leading).padding(13)
        .foregroundColor(kind == k ? mint : muted)
        .background(kind == k ? mint.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 16))
        .card()
    }.buttonStyle(.plain)
  }
  var body: some View {
    let list = filtered
    let batch = list.filter { cleaner.selected.contains($0.id) }
    let permanent = batch.first?.kind == .trash
    VStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Label(tr("本地磁盘容量", "Local disk capacity"), systemImage: "internaldrive").font(.headline).foregroundColor(mint)
          Spacer()
          Text(tr("本机磁盘 · 网络盘单列", "Local drives · network shown separately")).font(.caption).foregroundColor(muted)

        }
        DiskWideCapacity(volume: model.frame.disk.usage)
        if let report = attribution.report, report.rootReadable {
          Text(tr("最近空间分析：已查明 \(size(report.allocatedBytes))" + (report.cancelled ? "（部分结果）" : ""), "Last analysis: \(size(report.allocatedBytes)) accounted for" + (report.cancelled ? " (partial)" : "")))
            .font(.caption2).foregroundColor(muted)
        }
      }.padding(12).card()
      HStack {
        Text(tr("存储清理", "Storage cleanup")).font(.title2.bold())
        Text(cleaner.status).foregroundColor(muted)
        if !cleaner.details.isEmpty { Button(tr("详情", "Details")) { showDetails = true } }
        Spacer()
        Button(tr("完全磁盘访问权限 ↗", "Full Disk Access ↗")) {
          NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
          )
        }.help(
          tr(
            "按需在系统设置里添加 OhMyMac，重启后重新扫描。",
            "Add OhMyMac in System Settings if needed, relaunch and scan again."))
        if cleaner.scanning {
          Button(tr("停止", "Stop")) { cleaner.cancel() }
        }
      }
      if !cleaner.spaceReport.isEmpty { Text(cleaner.spaceReport).font(.caption).foregroundColor(muted).frame(maxWidth: .infinity, alignment: .leading) }
      HStack {
        category(nil)
        ForEach(Kind.allCases, id: \.self) { k in category(k) }
      }
      HStack {
        Text(
          kind?.rule
            ?? tr(
              "按大小列出符合条件的项目。移到废纸篓和永久删除需分开选择。",
              "Sorted by size. Move to Trash and permanent deletion require separate selections."))
        Spacer()
        Text(tr("\(list.count) 项", "\(list.count) items")).code()
        if kind == .trash {
          Button(tr("全选以清空", "Select all")) { cleaner.selected = Set(list.map(\.id)) }.disabled(
            list.isEmpty || cleaner.busy)
        }
      }.foregroundColor(muted)
      HStack(spacing: 12) {
        Text(tr("来源", "Source")).frame(width: 86)
        Text(tr("名称与位置", "Name and location")).frame(maxWidth: .infinity, alignment: .leading)
        Text(tr("列出原因", "Reason")).frame(width: 182, alignment: .leading)
        Text(tr("大小 ↓", "Size ↓")).frame(width: 92, alignment: .trailing)
      }.font(.caption).foregroundColor(muted).padding(.leading, 42).padding(.trailing, 54)
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(list) { item in
            CleanupRow(
              item: item,
              checked: Binding(
                get: { cleaner.selected.contains(item.id) },
                set: { flag in
                  if flag {
                    cleaner.selected.insert(item.id)
                  } else {
                    cleaner.selected.remove(item.id)
                  }
                }), locked: !batch.isEmpty && (item.kind == .trash) != permanent
            ) { inside in
              if inside { hovered = item } else if hovered?.id == item.id { hovered = nil }
            }
            Divider()
          }
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity).card().disabled(cleaner.busy)
        .overlay {
          if cleaner.scanning {
            ProgressView()
          } else if list.isEmpty {
            Label(
              tr("暂无符合条件的建议", "No recommendations"), systemImage: kind?.icon ?? "desktopcomputer"
            ).foregroundColor(muted)
          }
        }
      HStack(spacing: 8) {
        Image(systemName: "lightbulb").foregroundColor(mint)
        Text(
          hovered?.advice
            ?? tr("将鼠标移到任意一行，查看处理建议和可能的影响。", "Hover over an item for advice and possible effects.")
        )
        .font(.system(size: 12)).foregroundColor(hovered == nil ? muted : ThemeColors.label)
        .frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: 32)
      HStack {
        Text(tr("已选 \(batch.count) 项", "\(batch.count) selected")).foregroundColor(muted)
        Text(size(batch.reduce(0) { $0 + $1.bytes })).code(15).foregroundColor(mint)
        Spacer()
        Button(tr("取消选择", "Deselect")) { cleaner.selected = [] }.disabled(
          batch.isEmpty || cleaner.busy)
        Button(permanent ? tr("永久删除所选…", "Delete forever…") : tr("移到废纸篓…", "Move to Trash…")) {
          confirm = true
        }.disabled(
          batch.isEmpty || cleaner.busy || model.optimizer.busy)
      }
    }.onChange(of: cleaner.busy) { _ in hovered = nil }.sheet(isPresented: $confirm) {
      VStack(alignment: .leading, spacing: 16) {
        Text(
          permanent
            ? tr(
              "永久删除 \(batch.count) 项？此操作无法撤销。",
              "Permanently delete \(batch.count) items? This cannot be undone.")
            : tr("将 \(batch.count) 项移到废纸篓？", "Move \(batch.count) items to the Trash?")
        ).font(
          .headline)
        Text(
          tr(
            "选中的目录包括其中的全部内容。请核对以下路径。",
            "Folders include all their contents. Check these paths before proceeding."))
        ScrollView {
          Text(batch.map(\.id).joined(separator: "\n")).textSelection(.enabled).frame(
            maxWidth: .infinity, alignment: .leading)
        }
        HStack {
          Spacer()
          Button(tr("取消", "Cancel")) { confirm = false }.keyboardShortcut(.cancelAction)
          Button(
            permanent ? tr("确认永久删除", "Delete forever") : tr("确认移到废纸篓", "Move to Trash"),
            role: .destructive
          ) {
            confirm = false
            guard !model.optimizer.busy else { return }
            cleaner.apply(batch)
          }
        }
      }.padding(24).frame(width: 580, height: 340)
    }.sheet(isPresented: $showDetails) {
      VStack {
        ScrollView { Text(cleaner.details).textSelection(.enabled) }
        Button(tr("关闭", "Close")) { showDetails = false }
      }.padding().frame(width: 560, height: 340)
    }
  }
}
struct Dashboard: View {
  @ObservedObject var model: Monitor
  @StateObject private var cleaner: Cleaner
  @StateObject private var attribution: StorageAttributionModel
  @ObservedObject private var egress: EgressModel
  @ObservedObject private var optimizer: Optimizer
  @StateObject private var startup: StartupModel
  @StateObject private var hardware: HardwareModel
  @State private var showDiagnosis = false
  @State private var showOptimize = false
  @State private var showDisks = false
  @State private var showAttribution = false
  @State private var showHealth = false
  private var cleanupAllowed: Bool {
    !cleaner.busy && !optimizer.busy && !optimizer.scanning && !attribution.scanning
  }
  private var analysisAllowed: Bool { !cleaner.busy && !optimizer.busy && !optimizer.scanning }
  private var optimizationAllowed: Bool { !cleaner.busy && !attribution.scanning }
  private func openDiagnosis() { showDiagnosis = true }
  private func openHealth() { showHealth = true }
  private func openOptimization() { if optimizationAllowed { showOptimize = true } }
  private func openCleanup() { if cleanupAllowed { cleaner.quickClean() } }
  private func openAnalysis() {
    guard analysisAllowed else { return }
    showAttribution = true
    attribution.start()
  }
  @AppStorage(Preferences.languageKey) private var language = "auto"
  @AppStorage(Preferences.themeKey) private var themeChoice = ThemeMode.dark.rawValue
  let onThemeChange: (ThemeMode) -> Void
  private let previewEntry: PreviewEntry?
  @State private var tab: Int
  init(model: Monitor, egress: EgressModel, initialTab: Int = 0, cleaner: Cleaner? = nil, attribution: StorageAttributionModel? = nil, previewEntry: PreviewEntry? = nil, startup: StartupModel? = nil, onThemeChange: @escaping (ThemeMode) -> Void = { _ in }) {
    self.onThemeChange = onThemeChange
    self.egress = egress
    self.optimizer = model.optimizer
    _startup = StateObject(wrappedValue: startup ?? StartupModel())
    _hardware = StateObject(wrappedValue: HardwareModel())
    self.previewEntry = previewEntry
    _cleaner = StateObject(wrappedValue: cleaner ?? Cleaner())
    _attribution = StateObject(wrappedValue: attribution ?? StorageAttributionModel())
    self.model = model
    _tab = State(initialValue: initialTab)
  }
  var body: some View {
    VStack(spacing: 12) {
      header
      if tab == 0 {
        GeometryReader { area in
          // Reserve room for five rows when possible. Let the ranking scroll on short screens.
          let height = min(448, max(336, area.size.height - 14 - 235))
          VStack(spacing: 14) {
            HStack(spacing: 14) {
              ForEach(0..<3) { i in Metric(model: model, index: i, height: height) }
              DiskMetric(model: model, tab: $tab, height: height)
            }.frame(height: height)
            ProcessList(model: model, compact: true, tab: $tab)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else if tab == 1 {
        ProcessList(model: model, compact: false, tab: $tab)
      } else if tab == 2 {
        CleanupView(cleaner: cleaner, model: model, attribution: attribution)
      } else if tab == 3 {
        NetworkView(egress: egress, monitorVisible: model.visible, visibilityChanges: model.$visible.eraseToAnyPublisher())
      } else if tab == 4 {
        StartupView(model: startup)
      } else if tab == 5 {
        Information(hardware: hardware)
      } else {
        SettingsPage(model: model, language: $language, theme: $themeChoice)
      }
    }.padding(18).frame(minWidth: 920, minHeight: 660).background(panelColor).foregroundColor(ThemeColors.label)
    .tint(mint).preferredColorScheme(ThemeMode.resolved(themeChoice).colorScheme)
    .onChange(of: themeChoice) { value in onThemeChange(ThemeMode.resolved(value)) }
    .environment(\.locale, Locale(identifier: Preferences.chinese(language) ? "zh-Hans" : "en"))
    .id(language)
    .onAppear {
      if previewEntry == .diagnose { DispatchQueue.main.async { openDiagnosis() } }
      if previewEntry == .health { DispatchQueue.main.async { openHealth() } }
      if previewEntry == .optimize { DispatchQueue.main.async { openOptimization() } }
      if previewEntry == .cleanup { DispatchQueue.main.async { openCleanup() } }
      if previewEntry == .diskAnalysis { DispatchQueue.main.async { openAnalysis() } }
    }
    .sheet(isPresented: $showDiagnosis) {
      DiagnosisView(model: model, fixture: previewEntry == .diagnose ? DiagnosisInputs(pressure: .warning, startup: VolumeUsage(capacity: 245_000_000_000, available: 8_000_000_000, format: "APFS"), measuredAt: model.frame.sample.date) : nil).frame(width: 850, height: 590).background(panelColor)
    }.sheet(isPresented: $showOptimize) {
      OptimizeView(optimizer: optimizer, cleanupBusy: !optimizationAllowed,
        close: { showOptimize = false }).padding(18).frame(width: 850, height: 590)
        .background(panelColor).foregroundColor(ThemeColors.label)
    }.sheet(isPresented: $showDisks) {
      VStack {
        DiskOverview(disk: model.frame.disk)
        Button(tr("关闭", "Close")) { showDisks = false }.keyboardShortcut(.cancelAction)
      }.padding(15).frame(width: 850, height: 530)
    }.sheet(isPresented: $showAttribution) {
      StorageAttributionView(model: attribution, scanAllowed: analysisAllowed,
        close: { showAttribution = false }).frame(width: 850, height: 575)
    }.sheet(isPresented: $showHealth) {
      VStack(spacing: 0) {
        DeviceHealthView(model: model, fixture: previewEntry == .health)
        Button(tr("关闭", "Close")) { showHealth = false }.keyboardShortcut(.cancelAction).padding(10)
      }.frame(width: 850, height: 590).background(panelColor)
    }
  }
  func operationButtons(compact: Bool) -> some View {
    HStack(spacing: compact ? 5 : 8) {
      switch tab {
      case 0:
        Button(tr("一键诊断", compact ? "Diagnose" : "One-click Diagnosis"), action: openDiagnosis)
          .buttonStyle(.borderedProminent).tint(colors[1]).accessibilityIdentifier("ohmymac.diagnosis")
          .accessibilityLabel(tr("一键诊断", "One-click Diagnosis"))
        Button(tr("一键优化", compact ? "Optimize" : "One-click Optimize"), action: openOptimization)
          .buttonStyle(.borderedProminent).tint(mint).disabled(!optimizationAllowed).accessibilityIdentifier("ohmymac.optimize")
          .accessibilityLabel(tr("一键优化", "One-click Optimize"))
      case 2:
        Button { showDisks = true } label: { Image(systemName: "list.bullet.rectangle") }
          .accessibilityLabel(tr("各磁盘详情", "All disks")).help(tr("各磁盘详情", "All disks"))
        Button(tr("一键清理", compact ? "Cleanup" : "One-click Cleanup"), action: openCleanup)
          .buttonStyle(.borderedProminent).tint(mint).disabled(!cleanupAllowed)
          .accessibilityIdentifier("ohmymac.cleanup").accessibilityLabel(tr("一键清理", "One-click Cleanup"))
          .help(tr("扫描并自动删除严格验证的已退出浏览器缓存；其余项目须核对确认。", "Scans and removes only verified closed-browser caches; other items require review and confirmation."))
        Button(tr("磁盘分析", compact ? "Analyze" : "Disk Analysis"), action: openAnalysis)
          .buttonStyle(.borderedProminent).tint(colors[1]).disabled(!analysisAllowed)
          .accessibilityIdentifier("ohmymac.diskAnalysis").accessibilityLabel(tr("磁盘分析", "Disk Analysis"))
          .help(tr("查看哪些目录占用了磁盘空间，仅分析不删除。", "See which folders are using disk space; analysis only."))
      case 3:
        Button(egress.loading ? tr("查询中…", "Checking…") : tr("刷新公网 IP", compact ? "Refresh IP" : "Refresh public IP")) { egress.refresh() }
          .disabled(egress.loading).accessibilityLabel(tr("刷新公网 IP", "Refresh public IP"))
      case 4:
        Button(tr("重新读取", "Refresh")) { startup.refresh() }.disabled(startup.scanning)
        Button(tr("打开登录项设置", compact ? "Login Items" : "Open Login Items")) { StartupView.openLoginItems(fixture: startup.fixture) }
          .buttonStyle(.borderedProminent).tint(mint).accessibilityLabel(tr("打开登录项设置", "Open Login Items"))
      case 5:
        Button(tr("刷新配置", compact ? "Refresh" : "Refresh hardware")) { hardware.refresh() }
          .disabled(hardware.busy).accessibilityLabel(tr("刷新配置", "Refresh hardware"))
        Button(tr("查看健康状态", compact ? "Health" : "Check health"), action: openHealth)
          .buttonStyle(.borderedProminent).tint(mint).accessibilityLabel(tr("查看健康状态", "Check health"))
      default: EmptyView()
      }
    }.controlSize(.regular).fixedSize(horizontal: true, vertical: false)
      .accessibilityIdentifier("ohmymac.headerOperations")
  }
  var header: some View {
    ViewThatFits(in: .horizontal) {
      headerLayout(compactTabs: false, compactActions: false, iconOnlyBrand: false)
      headerLayout(compactTabs: true, compactActions: false, iconOnlyBrand: false)
      headerLayout(compactTabs: false, compactActions: true, iconOnlyBrand: false)
      headerLayout(compactTabs: true, compactActions: true, iconOnlyBrand: false)
      headerLayout(compactTabs: true, compactActions: true, iconOnlyBrand: true)
    }.frame(maxWidth: .infinity)
  }
  func headerLayout(compactTabs: Bool, compactActions: Bool, iconOnlyBrand: Bool) -> some View {
    HStack(spacing: compactTabs || compactActions ? 6 : 10) {
      HStack(spacing: 5) {
        Image(nsImage: AppleMark.normal).resizable().frame(width: 23, height: 23).foregroundColor(mint)
        if !iconOnlyBrand { Text("OhMyMac").font(.system(size: 20, weight: .bold, design: .rounded)) }
      }.fixedSize(horizontal: true, vertical: false).accessibilityLabel("OhMyMac")
      Spacer(minLength: 5)
      tabs(compact: compactTabs)
      Spacer(minLength: 5)
      operationButtons(compact: compactActions)
        .frame(width: Preferences.useChinese ? 200 : (compactActions ? 190 : 290), alignment: .trailing)
    }.frame(height: 40)
  }
  func tabs(compact: Bool) -> some View {
    let names = [
      tr("监控", "Monitor"), tr("程序", "Processes"), tr("磁盘", "Disk"), tr("网络", "Network"),
      tr("启动", "Startup"), tr("信息", "Info"), tr("设置", "Settings"),
    ]
    let icons = [
      "chart.xyaxis.line", "square.stack.3d.up", "internaldrive", "network", "power", "info.circle", "gearshape",
    ]
    return HStack(spacing: compact ? 2 : 4) {
      ForEach(0..<7) { i in
        Button {
          tab = i
        } label: {
          Group {
            if compact { Text(names[i]) } else { Label(names[i], systemImage: icons[i]) }
          }
          .font(.subheadline.weight(.semibold)).lineLimit(1)
          .padding(.horizontal, compact ? 5 : 6).frame(height: 32)
          .foregroundColor(tab == i ? mint : muted)
          .background(tab == i ? mint.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).accessibilityLabel(names[i]).accessibilityAddTraits(tab == i ? .isSelected : [])
      }
    }.padding(4).card().fixedSize(horizontal: true, vertical: false)
  }
}
