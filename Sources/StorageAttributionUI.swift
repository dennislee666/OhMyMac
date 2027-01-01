import SwiftUI

@MainActor final class StorageAttributionModel: ObservableObject {
  @Published private(set) var report: StorageAttributionResult?
  @Published private(set) var reading: StorageAttributionProgress?
  @Published private(set) var volume: VolumeUsage?
  @Published private(set) var scanning = false
  @Published private(set) var cancelling = false
  @Published private(set) var completedAt: Date?
  private var task: Task<Void, Never>?
  private var generation = UUID()
  private let fixture: Bool

  init(fixture: Bool = false) { self.fixture = fixture }
  func preview(_ result: StorageAttributionResult, volume: VolumeUsage?) {
    guard fixture else { return }
    self.report = result
    self.volume = volume
    completedAt = Date()
  }
  func start() {
    guard !fixture, !scanning else { return }
    generation = UUID()
    let run = generation
    scanning = true; cancelling = false; reading = nil; report = nil; volume = nil
    completedAt = nil
    task = Task.detached(priority: .utility) { [weak self] in
      let result = StorageAttributionScanner.scan(isCancelled: {
        Task<Never, Never>.isCancelled
      }, progress: { progress in
        Task { @MainActor [weak self] in
          guard let self, self.generation == run, self.scanning else { return }
          self.reading = progress
        }
      })
      let usage = VolumeUsage.read()
      await MainActor.run { [weak self] in
        guard let self, self.generation == run else { return }
        self.report = result
        self.volume = usage
        self.completedAt = Date()
        self.scanning = false; self.cancelling = false; self.task = nil
      }
    }
  }
  func cancel() {
    guard scanning else { return }
    cancelling = true
    task?.cancel()
  }
}

private struct AttributionStyle {
  let title: String
  let hint: String
  let color: Color
  static func forKey(_ key: String) -> AttributionStyle {
    switch key {
    case "apps": return AttributionStyle(title: tr("应用程序", "Applications"), hint: tr("应用包、安装的软件", "App bundles and installed software"), color: colors[1])
    case "userFiles": return AttributionStyle(title: tr("用户文件", "User files"), hint: tr("文稿、媒体及个人目录", "Documents, media and personal folders"), color: mint)
    case "downloads": return AttributionStyle(title: tr("下载", "Downloads"), hint: tr("各用户下载目录", "User download folders"), color: ThemeColors.cyan)
    case "cachesLogs": return AttributionStyle(title: tr("缓存与日志", "Caches & logs"), hint: tr("已知缓存、日志位置", "Known cache and log locations"), color: ThemeColors.warning)
    case "appSupport": return AttributionStyle(title: tr("应用数据", "Application data"), hint: tr("Application Support、Containers 等", "Support, Containers and related folders"), color: colors[2])
    case "development": return AttributionStyle(title: tr("开发环境", "Development"), hint: tr("Xcode、Docker、Homebrew 等", "Xcode, Docker, Homebrew and related tools"), color: ThemeColors.development)
    case "iosBackups": return AttributionStyle(title: tr("iOS 本机备份", "iOS device backups"), hint: tr("MobileSync/Backup", "MobileSync/Backup"), color: ThemeColors.pink)
    case "trash": return AttributionStyle(title: tr("废纸篓", "Trash"), hint: tr("本地废纸篓中的文件", "Files in local Trash"), color: ThemeColors.danger)
    default: return AttributionStyle(title: tr("系统及其他", "System & other"), hint: tr("未匹配类别的可读文件", "Readable files not matched elsewhere"), color: ThemeColors.gray)
    }
  }
}
private func categoryKey(_ total: StorageAttributionCategoryTotal) -> String { total.category.rawValue }
private func allocatedLabel(_ bytes: UInt64) -> String { size(bytes) }

struct StorageAttributionView: View {
  @ObservedObject var model: StorageAttributionModel
  let scanAllowed: Bool
  var close: (() -> Void)? = nil
  @State private var selectedCategory: String?
  @State private var drill: [StorageAttributionDirectory] = []
  private var sorted: [StorageAttributionCategoryTotal] {
    (model.report?.categories ?? []).sorted { $0.bytes == $1.bytes ? categoryKey($0) < categoryKey($1) : $0.bytes > $1.bytes }
  }
  private var active: StorageAttributionCategoryTotal? {
    sorted.first { categoryKey($0) == selectedCategory }
  }
  private var allDirectories: [StorageAttributionDirectory] {
    (active.map { [$0] } ?? sorted).flatMap(\.largestDirectories)
      .sorted { $0.bytes == $1.bytes ? $0.path < $1.path : $0.bytes > $1.bytes }
  }
  private var currentDirectories: [StorageAttributionDirectory] {
    guard let node = drill.last else { return Array(allDirectories.prefix(20)) }
    return node.children.sorted { $0.bytes > $1.bytes }
  }
  private func amount(_ label: String, _ value: UInt64?, hint: String, tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label).font(.caption.weight(.semibold)).foregroundColor(tint)
      Text(value.map(allocatedLabel) ?? "—").code(23).lineLimit(1).minimumScaleFactor(0.75)
      Text(hint).font(.caption2).foregroundColor(muted).lineLimit(2)
    }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Label(tr("磁盘空间分析", "Disk space attribution"), systemImage: "chart.pie.fill")
            .font(.title2.bold()).foregroundColor(mint)
          Text(tr("看看哪些文件占空间 · 只读 · 不扫描外置及网络盘", "See what takes up space · read-only · excludes external/network drives"))
            .font(.caption).foregroundColor(muted)
        }
        Spacer()
        if model.scanning {
          Button(model.cancelling ? tr("正在取消…", "Cancelling…") : tr("取消扫描", "Cancel scan")) {
            model.cancel()
          }.disabled(model.cancelling)
        } else {
          Button(model.report == nil ? tr("开始分析", "Analyze") : tr("重新分析", "Reanalyze")) {
            selectedCategory = nil; drill = []; model.start()
          }.buttonStyle(.borderedProminent).tint(mint).disabled(!scanAllowed)
        }
        if let close { Button(tr("关闭", "Close"), action: close).keyboardShortcut(.cancelAction) }
      }
      if model.scanning {
        VStack(alignment: .leading, spacing: 10) {
          ProgressView().progressViewStyle(.linear).tint(mint)
          Text(tr("正在查找占用空间的文件；总文件数事先未知。", "Finding files that use space; the total file count is not known ahead of time.")).font(.caption)
          HStack {
            Text(tr("已读 \(model.reading?.entries ?? 0) 项", "\(model.reading?.entries ?? 0) entries"))
            Spacer()
            Text(allocatedLabel(model.reading?.allocatedBytes ?? 0)).code(14)
            Spacer()
            Text(tr("无法读取 \(model.reading?.unreadableEntries ?? 0) 项", "\(model.reading?.unreadableEntries ?? 0) unreadable"))
          }.foregroundColor(muted)
        }.padding(18).card()
        Spacer()
      } else if let report = model.report {
        let volume = model.volume?.used
        let difference: UInt64? = report.rootReadable && !report.cancelled ? volume.flatMap { $0 >= report.allocatedBytes ? $0 - report.allocatedBytes : nil } : nil
        HStack(spacing: 10) {
          amount(tr("已查明的文件占用", "Files accounted for"), report.rootReadable ? report.allocatedBytes : nil,
            hint: tr("文件实际分配的空间", "Disk space allocated to files"), tint: mint)
          amount(tr("系统显示已用", "System-reported usage"), volume,
            hint: tr("系统报告的共享磁盘空间", "System-reported shared storage"), tint: colors[1])
          amount(tr("暂未解释的差值", "Unexplained difference"), difference,
            hint: report.cancelled || !report.rootReadable ? tr("分析尚未完整完成", "Analysis was incomplete") : (volume ?? .max) < report.allocatedBytes ? tr("分配块合计超过容量读数", "Allocated total exceeds pool usage") : tr("不代表可清理垃圾", "Not necessarily reclaimable space"), tint: ThemeColors.warning)
        }
        if report.cancelled || !report.rootReadable {
          Label(report.cancelled ? tr("已取消，以下是部分结果", "Cancelled — partial results only") :
            tr("启动数据卷无法完整读取", "Startup data volume could not be read"), systemImage: "exclamationmark.triangle")
            .foregroundColor(ThemeColors.warning).font(.caption)
        }
        if report.allocatedBytes > 0 {
          GeometryReader { area in
            HStack(spacing: 1) {
              ForEach(sorted.indices, id: \.self) { i in
                let row = sorted[i]
                if row.bytes > 0 {
                  Rectangle().fill(AttributionStyle.forKey(categoryKey(row)).color)
                    .frame(width: max(0, (area.size.width - CGFloat(max(0, sorted.count - 1))) * CGFloat(Double(row.bytes) / Double(report.allocatedBytes))))
                }
              }
            }.clipShape(Capsule())
          }.frame(height: 18)
        }
        HStack(alignment: .top, spacing: 12) {
          VStack(alignment: .leading, spacing: 7) {
            HStack {
              Text(tr("占用类别", "Categories")).font(.headline)
              Spacer()
              Button(tr("全部", "All")) { selectedCategory = nil; drill = [] }.disabled(selectedCategory == nil)
            }
            ScrollView {
              LazyVStack(spacing: 4) {
                ForEach(sorted.indices, id: \.self) { i in
                  let row = sorted[i], key = categoryKey(row)
                  let style = AttributionStyle.forKey(key)
                  Button {
                    selectedCategory = selectedCategory == key ? nil : key
                    drill = []
                  } label: {
                    HStack(spacing: 8) {
                      Circle().fill(style.color).frame(width: 8, height: 8)
                      VStack(alignment: .leading, spacing: 2) {
                        Text(style.title).font(.callout.weight(.medium))
                        Text(style.hint).font(.caption2).foregroundColor(muted).lineLimit(1)
                      }
                      Spacer(minLength: 4)
                      VStack(alignment: .trailing, spacing: 2) {
                        Text(allocatedLabel(row.bytes)).code(12)
                        Text(percent(report.allocatedBytes > 0 ? 100 * Double(row.bytes) / Double(report.allocatedBytes) : nil)).code(10).foregroundColor(muted)
                      }
                    }.padding(7).background(selectedCategory == key ? style.color.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
                      .contentShape(Rectangle())
                  }.buttonStyle(.plain).accessibilityLabel(style.title + " " + allocatedLabel(row.bytes))
                }
              }
            }
          }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card()
          VStack(alignment: .leading, spacing: 7) {
            HStack {
              Text(active.map { AttributionStyle.forKey(categoryKey($0)).title } ?? tr("最大目录", "Largest folders")).font(.headline)
              Spacer()
              if !drill.isEmpty {
                Button(tr("返回上一级", "Back")) { drill.removeLast() }
              }
            }
            if let path = drill.last?.path {
              Text(path.replacingOccurrences(of: "/System/Volumes/Data", with: "")).font(.caption2).foregroundColor(muted).lineLimit(1).truncationMode(.middle).help(path)
            } else {
              Text(tr("按占用大小排列；文件夹与其中子文件夹不能相加", "Largest folders first; folders and their contents overlap")).font(.caption2).foregroundColor(muted)
            }
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(currentDirectories.indices, id: \.self) { i in
                  let row = currentDirectories[i]
                  let path = row.path
                  let canDrill = !row.children.isEmpty
                  let grouped = path.hasSuffix("/…")
                  HStack {
                    Button {
                      if canDrill { drill.append(row) }
                    } label: {
                      HStack(spacing: 5) {
                        Image(systemName: canDrill ? "folder.fill.badge.plus" : "folder")
                        VStack(alignment: .leading, spacing: 2) {
                          Text(grouped ? tr("其他目录（合并）", "Other folders (grouped)") : URL(fileURLWithPath: path).lastPathComponent).lineLimit(1).truncationMode(.middle)
                          Text(path.replacingOccurrences(of: "/System/Volumes/Data", with: "")).font(.caption2).lineLimit(1).truncationMode(.middle).foregroundColor(muted)
                        }
                        Spacer(minLength: 2)
                        Text(allocatedLabel(row.bytes)).code(12)
                        if canDrill { Image(systemName: "chevron.right").font(.caption2).foregroundColor(muted) }
                      }.contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(!canDrill).foregroundColor(ThemeColors.label).help(path)
                    Button {
                      NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    } label: { Image(systemName: "magnifyingglass") }.help(tr("在访达中显示", "Show in Finder")).disabled(grouped)
                  }.padding(.vertical, 4)
                  Divider()
                }
                if currentDirectories.isEmpty { Text(tr("没有更多可核实的目录明细", "No more verified folder details")).font(.caption).foregroundColor(muted) }
              }
            }
          }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card()
        }
        HStack {
          Text(tr("扫描 \(report.entries) 项 · 无法读取 \(report.unreadableEntries)（权限 \(report.permissionDeniedEntries)） · 跳过挂载 \(report.skippedMounts) · 链接 \(report.skippedSymlinks)",
                  "\(report.entries) entries · \(report.unreadableEntries) unreadable (\(report.permissionDeniedEntries) permission) · \(report.skippedMounts) mounts · \(report.skippedSymlinks) symlinks skipped"))
            .font(.caption2).foregroundColor(muted)
          Spacer()
          if let date = model.completedAt { Text(date.formatted(date: .omitted, time: .standard)).code(10).foregroundColor(muted) }
        }
        Text(tr("系统快照、共享文件空间、可自动释放的空间和受保护文件可能无法查明。图形只反映这次能读取的文件占用，不能精确解释 macOS「系统数据」，更不代表可以清除。",
                "System snapshots, shared storage, purgeable files and protected locations may not reconcile individually. This chart reflects readable allocated files only, not an exact System Data breakdown or deletable space."))
          .font(.caption2).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
      } else {
        VStack(spacing: 12) {
          Image(systemName: "chart.pie").font(.system(size: 40)).foregroundColor(mint)
          Text(tr("看看哪些目录占用了空间", "Find what is using disk space")).font(.headline)
          Text(tr("点击开始分析。只读检查启动数据卷，不打开文件内容、不清理任何项目。", "Choose Analyze. Reads startup-volume metadata, not file contents; nothing is deleted."))
            .foregroundColor(muted).font(.caption)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).card()
      }
    }.padding(16).foregroundColor(ThemeColors.label).background(panelColor)
      .onDisappear { model.cancel() }
  }
}
