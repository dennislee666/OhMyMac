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
  @State private var showDiagnosis = false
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
        Spacer()
        if compact {
          Button(tr("一键诊断", "Diagnose")) { showDiagnosis = true }.buttonStyle(.borderedProminent).tint(colors[1])
          Button(tr("一键优化", "Optimize")) { tab = 5 }.buttonStyle(.borderedProminent).tint(mint)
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
      .sheet(isPresented: $showDiagnosis) {
        DiagnosisView(model: model).frame(width: 850, height: 590).background(panelColor)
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
  @State private var showDisks = false
  @State private var showAttribution = false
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
          Button(tr("空间分析", "Space analysis")) { showAttribution = true }
            .buttonStyle(.borderedProminent).tint(mint)
            .help(tr("查看哪些目录占用了磁盘空间，仅分析不删除。", "See which folders are using disk space; analysis only."))
          Button(tr("各磁盘详情", "All disks")) { showDisks = true }
        }
        DiskWideCapacity(volume: model.frame.disk.usage)
        if let report = attribution.report, report.rootReadable {
          Text(tr("最近空间分析：已查明 \(size(report.allocatedBytes))" + (report.cancelled ? "（部分结果）" : ""), "Last analysis: \(size(report.allocatedBytes)) accounted for" + (report.cancelled ? " (partial)" : "")))
            .font(.caption2).foregroundColor(muted)
        }
      }.padding(12).card().sheet(isPresented: $showDisks) {
        VStack {
          DiskOverview(disk: model.frame.disk)
          Button(tr("关闭", "Close")) { showDisks = false }.keyboardShortcut(.cancelAction)
        }.padding(15).frame(width: 850, height: 530)
      }.sheet(isPresented: $showAttribution) {
        StorageAttributionView(model: attribution, scanAllowed: !cleaner.busy && !model.optimizer.busy,
          close: { showAttribution = false }).frame(width: 850, height: 575)
      }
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
        Button(tr("一键清理", "Quick clean")) { cleaner.quickClean() }
          .buttonStyle(.borderedProminent).tint(mint)
          .disabled(cleaner.busy || model.optimizer.busy)
          .help(tr("仅永久清除已退出浏览器的安全可重建网页缓存，不清空垃圾箱。", "Permanently removes only verified rebuildable caches of closed browsers; never empties Trash."))
        Button(cleaner.scanning ? tr("取消扫描", "Stop scan") : tr("开始扫描", "Scan")) {
          if cleaner.scanning { cleaner.cancel() } else { cleaner.start() }
        }.buttonStyle(.borderedProminent).tint(mint).disabled((cleaner.busy && !cleaner.scanning) || model.optimizer.busy)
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
  @StateObject private var attribution = StorageAttributionModel()
  @AppStorage(Preferences.languageKey) private var language = "auto"
  @AppStorage(Preferences.themeKey) private var themeChoice = ThemeMode.dark.rawValue
  let onThemeChange: (ThemeMode) -> Void
  @State private var tab: Int
  init(model: Monitor, initialTab: Int = 0, cleaner: Cleaner? = nil, onThemeChange: @escaping (ThemeMode) -> Void = { _ in }) {
    self.onThemeChange = onThemeChange
    _cleaner = StateObject(wrappedValue: cleaner ?? Cleaner())
    self.model = model
    _tab = State(initialValue: initialTab)
  }
  var body: some View {
    VStack(spacing: 14) {
      header
      if tab == 0 {
        GeometryReader { area in
          // Reserve room for five rows when possible. Let the ranking scroll on short screens.
          let height = min(448, max(348, area.size.height - 14 - 278))
          VStack(spacing: 14) {
            HStack(spacing: 14) {
              ForEach(0..<3) { i in Metric(model: model, index: i, height: height) }
              DiskMetric(model: model, tab: $tab)
            }.frame(height: height)
            ProcessList(model: model, compact: true, tab: $tab)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else if tab == 1 {
        ProcessList(model: model, compact: false, tab: $tab)
      } else if tab == 2 {
        CleanupView(cleaner: cleaner, model: model, attribution: attribution)
      } else if tab == 3 {
        Information(model: model)
      } else if tab == 4 {
        SettingsPage(model: model, language: $language, theme: $themeChoice)
      } else if tab == 5 {
        OptimizeView(optimizer: model.optimizer, cleanupBusy: cleaner.busy)
      } else if tab == 6 {
        NetworkView(monitorVisible: model.visible, visibilityChanges: model.$visible.eraseToAnyPublisher())
      } else {
        StartupView()
      }
    }.padding(18).frame(minWidth: 920, minHeight: 660).background(panelColor).foregroundColor(ThemeColors.label)
    .tint(mint).preferredColorScheme(ThemeMode.resolved(themeChoice).colorScheme)
    .onChange(of: themeChoice) { value in onThemeChange(ThemeMode.resolved(value)) }
    .environment(\.locale, Locale(identifier: Preferences.chinese(language) ? "zh-Hans" : "en"))
    .id(language)
  }
  var header: some View {
    HStack {
      Image(nsImage: AppleMark.normal).resizable().frame(width: 23, height: 23).foregroundColor(
        mint)
      Text("OhMyMac").font(.system(size: 20, weight: .bold, design: .rounded))
      Spacer()
      tabs
      Spacer()
      Circle().fill(mint).frame(width: 7, height: 7).shadow(color: mint, radius: 4)
      Text(
        model.warning.isEmpty
          ? tr("实时采样 · \(model.seconds) 秒", "Live · \(model.seconds) s") : model.warning
      ).font(.caption).foregroundColor(
        muted)
      Menu {
        Button(tr("退出 OhMyMac", "Quit OhMyMac")) { NSApp.terminate(nil) }.keyboardShortcut("q")
      } label: {
        Image(systemName: "ellipsis.circle")
      }.menuStyle(.borderlessButton).fixedSize()
    }
  }
  var tabs: some View {
    HStack(spacing: 4) {
      ForEach(0..<8) { i in
        Button {
          tab = i
        } label: {
          Label(
            [
              tr("监控", "Monitor"), tr("程序", "Processes"), tr("磁盘", "Disk"), tr("信息", "Info"),
              tr("设置", "Settings"), tr("优化", "Optimize"), tr("网络", "Network"), tr("启动", "Startup"),
            ][i],
            systemImage: [
              "chart.xyaxis.line", "square.stack.3d.up", "internaldrive", "info.circle", "gearshape", "bolt.circle", "network", "power",
            ][i]
          )
          .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 6).frame(height: 32)
          .foregroundColor(tab == i ? mint : muted)
          .background(tab == i ? mint.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain)
      }
    }.padding(4).card()
  }
}
