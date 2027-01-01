import SwiftUI

private struct ResourceCards: View {
  let before: ResourceReading?
  let after: ResourceReading?
  var body: some View {
    HStack(spacing: 12) {
      resource("CPU", symbol: "cpu", tint: mint,
        value: percent(before?.sample.values[0]), after: percent(after?.sample.values[0]))
      resource("GPU", symbol: "display", tint: colors[1],
        value: percent(before?.sample.values[1]), after: percent(after?.sample.values[1]))
      resource(tr("内存", "Memory"), symbol: "memorychip", tint: colors[2],
        value: before?.memoryBytes.map(size) ?? "—", after: after?.memoryBytes.map(size) ?? "—")
      resource(tr("交换空间", "Swap"), symbol: "arrow.left.arrow.right", tint: ThemeColors.warning,
        value: before?.swap.map { size($0.used) } ?? "—", after: after?.swap.map { size($0.used) } ?? "—")
    }
  }
  func resource(_ name: String, symbol: String, tint: Color, value: String, after newValue: String) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Label(name, systemImage: symbol).font(.caption.weight(.semibold)).foregroundColor(tint)
      Text(value).code(23).lineLimit(1).minimumScaleFactor(0.75)
      if after != nil {
        Text(tr("优化后：", "After: ") + newValue).code(12).lineLimit(1).foregroundColor(muted)
      } else {
        Text(tr("当前实测", "Live measurement")).font(.caption).foregroundColor(muted)
      }
    }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
  }
}
struct OptimizeView: View {
  @ObservedObject var optimizer: Optimizer
  let cleanupBusy: Bool
  var close: (() -> Void)? = nil
  @State var selectedApps = Set<String>()
  @State var selectedCaches = Set<String>()
  @State private var confirmation = false
  private var selectedNames: [String] {
    optimizer.suggestions.filter { selectedApps.contains($0.id) }.map(\.name)
  }
  private var chosenCaches: [Candidate] { optimizer.caches.filter { selectedCaches.contains($0.id) } }
  private var locked: Bool { optimizer.busy || cleanupBusy || optimizer.scanning }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 4) {
          Text(tr("一键资源优化", "One-click Optimize")).font(.title2.bold())
          Text(tr("先检查闲置应用与安全缓存，再由你确认优化。", "Check idle apps and safe caches, then confirm optimization."))
            .font(.caption).foregroundColor(muted)
        }
        Spacer()
        if optimizer.busy { ProgressView().controlSize(.small); Text(tr("正在等待实测…", "Measuring…")).foregroundColor(muted) }
        Button(tr("扫描安全缓存", "Scan safe caches")) {
          selectedCaches = []
          optimizer.scanCaches()
        }.disabled(locked)
        if let close { Button(tr("关闭", "Close"), action: close).keyboardShortcut(.cancelAction) }
      }
      ResourceCards(before: optimizer.result?.before ?? optimizer.current, after: optimizer.result?.after)
      if let record = optimizer.result {
        let exited = record.exited.count, waiting = record.waiting.count, skipped = record.skipped.count
        VStack(alignment: .leading, spacing: 3) {
          Text(tr("已退出 \(exited) · 仍在运行 \(waiting) · 跳过 \(skipped) · 缓存入废纸篓 \(record.movedCaches) 项",
                  "\(exited) exited · \(waiting) still open · \(skipped) skipped · \(record.movedCaches) caches moved to Trash"))
            .font(.callout.weight(.medium))
          Text(tr("缓存估算 \(size(record.cacheBytes))，不等于已释放磁盘。资源为真实前后读数，不是保证释放量。",
                  "Cache estimate \(size(record.cacheBytes)); not reclaimed disk space. Resource readings are measured, not promised savings."))
            .font(.caption).foregroundColor(muted)
          if !record.waiting.isEmpty || !record.skipped.isEmpty || !record.cacheFailures.isEmpty {
            Text((record.waiting + record.skipped + record.cacheFailures).joined(separator: " · "))
              .font(.caption).foregroundColor(ThemeColors.warning).lineLimit(2)
          }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).card()
      }
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Label(tr("闲置应用", "Idle applications"), systemImage: "moon.zzz")
              .font(.headline).foregroundColor(mint)
            Spacer()
            Button(tr("全选", "Select all")) {
              selectedApps = Set(optimizer.suggestions.map(\.id))
            }.disabled(locked || optimizer.suggestions.isEmpty)
          }
          Text(tr("至少连续 30 分钟 · 最近切换或活动立即排除", "At least 30 min continuously idle · activity resets evidence"))
            .font(.caption).foregroundColor(muted)
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
              if optimizer.suggestions.isEmpty {
                Text(tr("暂无可确认的闲置应用。已观察最长 \(optimizer.longest) 分钟。",
                        "No verified idle apps. Longest observed: \(optimizer.longest) min."))
                  .font(.callout).foregroundColor(muted).frame(maxWidth: .infinity, alignment: .leading)
              }
              ForEach(optimizer.suggestions) { item in
                HStack {
                  Toggle(isOn: Binding(get: { selectedApps.contains(item.id) }, set: {
                    if $0 { selectedApps.insert(item.id) } else { selectedApps.remove(item.id) }
                  })) {
                    VStack(alignment: .leading, spacing: 3) {
                      Text(item.name).lineLimit(1)
                      Text(tr("连续闲置 \(item.minutes) 分钟 · PID \(item.pid)",
                              "Idle \(item.minutes) min · PID \(item.pid)"))
                        .font(.caption2).foregroundColor(muted)
                    }
                  }
                  Spacer()
                  Text(size(item.memory)).code().foregroundColor(mint)
                }.help(tr("这是该应用当前占用的部分内存，不保证关闭后释放同样多。",
                          "Current resident memory is a guide, not a guaranteed saving."))
                Divider()
              }
            }
          }
          Text(tr("已保护系统服务、工作应用、终端、开发工具、远程控制、浏览器及未知应用类型。",
                  "System services, work apps, terminals, developer tools, remote tools, browsers and unknown types are protected."))
            .font(.caption).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
        }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card()
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Label(tr("可重建缓存", "Rebuildable caches"), systemImage: "archivebox")
              .font(.headline).foregroundColor(colors[1])
            Spacer()
            Button(tr("全选", "Select all")) {
              selectedCaches = Set(optimizer.caches.map(\.id))
            }.disabled(locked || optimizer.caches.isEmpty)
          }
          Text(tr("仅退出的受支持浏览器 · 不动登录、配置和文件", "Closed supported browsers only · no logins, settings or files"))
            .font(.caption).foregroundColor(muted)
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
              if optimizer.scanning {
                ProgressView().controlSize(.small)
              } else if optimizer.caches.isEmpty {
                Text(optimizer.cacheScanned
                  ? tr("暂无符合安全规则的缓存。", "No caches passed the safety rules.")
                  : tr("点击扫描查看缓存建议。", "Scan to review cache suggestions."))
                  .foregroundColor(muted).font(.callout)
              }
              ForEach(optimizer.caches) { item in
                HStack {
                  Toggle(isOn: Binding(get: { selectedCaches.contains(item.id) }, set: {
                    if $0 { selectedCaches.insert(item.id) } else { selectedCaches.remove(item.id) }
                  })) {
                    VStack(alignment: .leading, spacing: 3) {
                      Text(item.detail).lineLimit(1)
                      Text(item.id).font(.caption2).lineLimit(1).truncationMode(.middle).foregroundColor(muted)
                    }
                  }
                  Spacer()
                  Text(size(item.bytes)).code().foregroundColor(colors[1])
                }.help(item.tip)
                Divider()
              }
            }
          }
          Text(tr("仅移入废纸篓，可恢复；不会自动清空废纸篓。", "Moved to Trash and recoverable; Trash is never emptied here."))
            .font(.caption).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
        }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card()
      }.disabled(locked)
      Text(tr("由 macOS 自动管理内存和交换空间。正在工作的程序、无法确认闲置的程序不推荐关闭；不会强制清空内存或重置处理器。",
              "macOS manages memory and swap. Active apps or apps without verified idle evidence are not recommended; no forced memory purge or processor reset."))
        .font(.caption).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
      HStack {
        Text(tr("已选 \(selectedNames.count) 个应用、\(chosenCaches.count) 项缓存",
                "\(selectedNames.count) apps, \(chosenCaches.count) caches selected"))
          .font(.caption).foregroundColor(muted)
        Spacer()
        Button(tr("取消选择", "Deselect")) { selectedApps = []; selectedCaches = [] }
          .disabled(locked || (selectedApps.isEmpty && selectedCaches.isEmpty))
        Button(tr("一键优化…", "Optimize…")) { confirmation = true }
          .buttonStyle(.borderedProminent).tint(mint)
          .disabled(locked || (selectedNames.isEmpty && chosenCaches.isEmpty))
      }
    }
    .onAppear { if !cleanupBusy { optimizer.scanCaches() } }
    .onChange(of: optimizer.suggestions.map(\.id)) { ids in selectedApps.formIntersection(ids) }
    .onChange(of: optimizer.caches.map(\.id)) { ids in selectedCaches.formIntersection(ids) }
    .sheet(isPresented: $confirmation) {
      VStack(alignment: .leading, spacing: 16) {
        Text(tr("确认一键优化", "Confirm optimization")).font(.headline)
        Text(tr("只请求正常退出所选应用。应用可能询问是否保存文件；尚未退出的应用不会被强制结束。所选缓存移入废纸篓。",
                "Only normal quit requests will be sent. Apps may ask to save changes; remaining apps are never force-quit. Selected caches move to Trash."))
        ScrollView {
          Text((selectedNames + chosenCaches.map(\.id)).joined(separator: "\n"))
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        HStack {
          Spacer()
          Button(tr("取消", "Cancel")) { confirmation = false }.keyboardShortcut(.cancelAction)
          Button(tr("确认优化", "Optimize")) {
            optimizer.apply(appIDs: selectedApps, cacheIDs: selectedCaches)
            selectedApps = []; selectedCaches = []; confirmation = false
          }.buttonStyle(.borderedProminent).tint(mint)
            .disabled(locked || (selectedNames.isEmpty && chosenCaches.isEmpty))
        }
      }.padding(24).frame(width: 580, height: 340)
    }
  }
}
