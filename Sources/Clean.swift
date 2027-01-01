import AppKit
import CoreServices

enum Kind: CaseIterable {
  case downloads, cache, apps, attachments, trash
  var title: String {
    switch self {
    case .downloads: return tr("下载大文件", "Downloads")
    case .cache: return tr("大缓存", "Web caches")
    case .apps: return tr("程序", "Apps")
    case .attachments: return tr("大附件", "Attachments")
    case .trash: return tr("垃圾箱", "Trash")
    }
  }
  var icon: String {
    switch self {
    case .downloads: return "arrow.down.circle"
    case .cache: return "archivebox"
    case .apps: return "square.grid.2x2"
    case .attachments: return "paperclip"
    case .trash: return "trash"
    }
  }
  var rule: String {
    switch self {
    case .downloads:
      return tr(
        "下载文件夹中至少 100 MiB 的完整文件，不含已识别的下载临时文件。",
        "Downloads of at least 100 MiB, excluding known partial files.")
    case .cache:
      return tr(
        "仅列出已退出浏览器的可重建网页缓存，至少 100 MiB。",
        "Rebuildable web caches of at least 100 MiB from closed browsers.")
    case .apps:
      return tr(
        "仅列出有 Spotlight 记录、超过 6 个月未使用且未运行的程序。",
        "Closed apps last used over six months ago, according to Spotlight.")
    case .attachments:
      return tr(
        "邮件和信息中至少 10 MiB、超过 90 天未修改的附件。",
        "Mail and Messages attachments ≥ 10 MiB, unchanged for over 90 days.")
    case .trash:
      return tr(
        "已移到本机废纸篓的项目。永久删除后无法撤销。", "Items in your local Trash. Permanent deletion cannot be undone.")
    }
  }
}

// Match a specific HTTP cache layout, never an arbitrary directory called “Cache”.
struct WebCache {
  let vendor, name, bundleID: String
  static let browsers = [
    WebCache(vendor: "Google/Chrome", name: "Chrome", bundleID: "com.google.Chrome"),
    WebCache(vendor: "Microsoft Edge", name: "Edge", bundleID: "com.microsoft.edgemac"),
    WebCache(vendor: "BraveSoftware/Brave-Browser", name: "Brave", bundleID: "com.brave.Browser"),
    WebCache(vendor: "Chromium", name: "Chromium", bundleID: "org.chromium.Chromium"),
    WebCache(vendor: "Vivaldi", name: "Vivaldi", bundleID: "com.vivaldi.Vivaldi"),
  ]
  static func match(_ url: URL, root: URL) -> WebCache? {
    let cache = url.deletingLastPathComponent()
    let profile = cache.deletingLastPathComponent()
    guard url.lastPathComponent == "Cache_Data", cache.lastPathComponent == "Cache",
      profile.lastPathComponent.range(of: "^(Default|Profile [0-9]+)$", options: .regularExpression)
        != nil
    else { return nil }
    return browsers.first {
      root.appending(path: $0.vendor).path == profile.deletingLastPathComponent().path
    }
  }
  var running: Bool {
    NSWorkspace.shared.runningApplications.contains {
      $0.bundleIdentifier == bundleID || $0.bundleIdentifier?.hasPrefix(bundleID + ".") == true
    }
  }
}

func lastUsed(_ url: URL) -> Date? {
  guard let item = MDItemCreate(nil, url.path as CFString) else { return nil }
  return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
}
func inactiveApp(_ date: Date?, now: Date) -> Bool {
  guard let date, let limit = Calendar.current.date(byAdding: .month, value: -6, to: now) else {
    return false
  }
  return date < limit
}
func runningApp(_ url: URL) -> Bool {
  NSWorkspace.shared.runningApplications.contains {
    $0.bundleURL?.standardizedFileURL.path == url.path
  }
}

let fm = FileManager.default
struct Identity: Equatable {
  let dev: dev_t
  let inode: ino_t
  let seconds, nanos: Int
  init?(_ url: URL) {
    var s = stat()
    guard lstat(url.path, &s) == 0, s.st_mode & S_IFMT != S_IFLNK else { return nil }
    dev = s.st_dev
    inode = s.st_ino
    seconds = s.st_ctimespec.tv_sec
    nanos = s.st_ctimespec.tv_nsec
  }
}
struct Candidate: Identifiable {
  let url: URL
  let root: URL
  let kind: Kind
  let bytes: UInt64
  let detail: String
  var note: String {
    switch kind {
    case .downloads: return tr("下载文件 ≥ 100 MiB", "Download ≥ 100 MiB")
    case .cache: return tr("\(detail) · 可重建网页缓存", "\(detail) · Web cache")
    case .apps: return tr("已 \(detail) 个月未使用", "Unused for \(detail) months")
    case .attachments: return tr("大附件 · 超过 90 天未修改", "Large · Unchanged > 90d")
    case .trash: return tr("已移入废纸篓", "Moved to Trash")
    }
  }
  var source: String {
    switch kind {
    case .downloads: return tr("下载", "Downloads")
    case .apps: return tr("程序", "Apps")
    case .cache: return tr("缓存", "Cache")
    case .trash: return tr("垃圾箱", "Trash")
    case .attachments:
      return root.pathComponents.contains("Messages") ? tr("信息附件", "Messages") : tr("邮件附件", "Mail")
    }
  }
  var advice: String {
    switch kind {
    case .downloads:
      if ["dmg", "pkg", "zip", "xip", "iso"].contains(url.pathExtension.lowercased()) {
        return tr(
          "确认安装或解压已完成、无需保留原包后再移除。",
          "Remove only if installation or extraction is complete and you no longer need the original package."
        )
      }
      return tr(
        "先在访达中打开核对。仅在已有备份或确认不再需要时移除。",
        "Check in Finder first. Remove only if backed up or no longer needed.")
    case .apps:
      return tr(
        "已超过 6 个月未使用。确认无需该程序且可重新安装后再移除，只处理应用本体。",
        "Unused for over six months. Check that you can reinstall it. Only the application bundle will be removed."
      )
    case .cache:
      return tr(
        "只移除浏览器可重建的网页资源缓存，不动程序、书签、密码和站点数据。首次访问可能需重新下载，暂时变慢。",
        "Only rebuildable web resources are removed. Apps, bookmarks, passwords and site data stay intact. Pages may load more slowly on the next visit."
      )
    case .attachments:
      return tr(
        "请先另存或备份重要附件。移除后可能无法从原消息中再次打开。",
        "Save important attachments first. The original message may lose access to this file.")
    case .trash:
      return tr(
        "确认不需要恢复后再永久删除，删除后无法撤销。",
        "Delete only if you will not need to restore this item. This cannot be undone.")
    }
  }
  var tip: String { "\(source) · \(note) · \(size(bytes))\n\(advice)\n\(id)" }
  let identity: Identity
  var id: String { url.path }
  func unchanged() -> Bool {
    let path = url.standardizedFileURL.path
    guard path.hasPrefix(root.standardizedFileURL.path + "/"),
      url.resolvingSymlinksInPath().path == path, Identity(url) == identity
    else { return false }
    if kind == .trash {
      return url.deletingLastPathComponent().path
        == fm.homeDirectoryForCurrentUser.appending(path: ".Trash").path
    }
    if kind == .apps {
      return !runningApp(url) && Bundle.main.bundleURL.standardizedFileURL.path != path
        && inactiveApp(lastUsed(url), now: Date())
    }
    if kind == .cache {
      guard root.path == fm.homeDirectoryForCurrentUser.appending(path: "Library/Caches").path,
        let browser = WebCache.match(url, root: root), !browser.running
      else { return false }
      let check = FinderScan()
      return check.cacheSize(url) != nil && !browser.running && Identity(url) == identity
    }
    return true
  }
}
final class FinderScan {
  var items = [Candidate]()
  var skipped = Set<String>()
  let keys: Set<URLResourceKey> = [
    .isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey, .fileSizeKey, .fileAllocatedSizeKey,
    .isPackageKey,
  ]
  var cancelled: () -> Bool = { false }
  func children(_ dir: URL) -> [URL] {
    do { return try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys)) } catch
    {
      if (error as NSError).code != NSFileReadNoSuchFileError { skipped.insert(dir.path) }
      return []
    }
  }
  func tree(_ url: URL, packages: Bool = true) -> FileManager.DirectoryEnumerator? {
    fm.enumerator(
      at: url, includingPropertiesForKeys: Array(keys),
      options: packages ? [] : [.skipsPackageDescendants]
    ) { path, _ in
      self.skipped.insert(path.path)
      return true
    }
  }
  var usage: (URL) -> Date? = lastUsed
  var appRunning: (URL) -> Bool = runningApp
  var browserRunning: (WebCache) -> Bool = { $0.running }
  let now = Date()
  // Chromium simple cache files have hashed names. Unknown content invalidates the whole entry.
  func cacheSize(_ dir: URL) -> UInt64? {
    guard dir.resolvingSymlinksInPath().path == dir.path, Identity(dir) != nil,
      let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys))
    else { return nil }
    var total: UInt64 = 0
    var index = false
    for file in files {
      guard !cancelled(), let v = try? file.resourceValues(forKeys: keys), v.isSymbolicLink == false
      else { return nil }
      if file.lastPathComponent == "index-dir" && v.isDirectory == true {
        guard
          let children = try? fm.contentsOfDirectory(
            at: file, includingPropertiesForKeys: Array(keys)),
          children.allSatisfy({ child in
            guard child.lastPathComponent == "the-real-index",
              let props = try? child.resourceValues(forKeys: keys)
            else { return false }
            return props.isRegularFile == true && props.isSymbolicLink == false
          })
        else { return nil }
        continue
      }
      guard v.isRegularFile == true else { return nil }
      if file.lastPathComponent == "index" {
        index = true
        continue
      }
      guard
        file.lastPathComponent.range(of: "^[0-9a-f]{16}_[01s]$", options: .regularExpression) != nil
      else { return nil }
      total += UInt64(v.fileAllocatedSize ?? 0)
    }
    return index && total >= 100 << 20 ? total : nil
  }
  func scanWebCaches(_ root: URL) {
    for browser in WebCache.browsers where !browserRunning(browser) {
      let vendor = root.appending(path: browser.vendor)
      guard vendor.resolvingSymlinksInPath().path == vendor.path else { continue }
      for profile in children(vendor) {
        if cancelled() { return }
        let url = profile.appending(path: "Cache/Cache_Data")
        guard WebCache.match(url, root: root) != nil, let identity = Identity(url),
          let bytes = cacheSize(url), !browserRunning(browser)
        else { continue }
        items.append(
          Candidate(
            url: url, root: root, kind: .cache, bytes: bytes,
            detail: browser.name, identity: identity))
      }
    }
  }
  func add(_ url: URL, root: URL, kind: Kind, note: String = "", minimum: Int = 0) {
    guard !cancelled(), let info = try? url.resourceValues(forKeys: keys),
      info.isSymbolicLink != true, let identity = Identity(url),
      url.resolvingSymlinksInPath().path == url.path
    else { return }
    var bytes = UInt64(info.fileSize ?? 0)
    if info.isDirectory == true {
      guard minimum == 0, let iterator = tree(url) else { return }
      bytes = 0
      for case let child as URL in iterator {
        if cancelled() { return }
        if let v = try? child.resourceValues(forKeys: keys), v.isRegularFile == true,
          v.isSymbolicLink != true
        {
          bytes += UInt64(v.fileAllocatedSize ?? v.fileSize ?? 0)
        }
      }
    } else if info.isRegularFile != true || bytes < minimum {
      return
    }
    items.append(
      Candidate(url: url, root: root, kind: kind, bytes: bytes, detail: note, identity: identity))
  }
  func scan(_ root: URL, _ kind: Kind) {
    guard !cancelled(), root.resolvingSymlinksInPath().path == root.path else { return }
    if kind == .cache {
      scanWebCaches(root)
      return
    }
    if kind == .trash {
      for child in children(root) where child.lastPathComponent != ".DS_Store" {
        if cancelled() { return }
        add(child, root: root, kind: kind)
      }
      return
    }
    guard let iterator = tree(root, packages: false) else { return }
    for case let url as URL in iterator {
      if cancelled() { return }
      let ext = url.pathExtension.lowercased()
      if url.lastPathComponent.hasPrefix(".")
        || ["download", "crdownload", "part", "partial", "tmp", "opdownload", "aria2"].contains(ext)
      {
        iterator.skipDescendants()
        continue
      }
      switch kind {
      case .apps:
        guard ext == "app", url.path != Bundle.main.bundleURL.path else { continue }
        iterator.skipDescendants()
        guard let date = usage(url), inactiveApp(date, now: now), !appRunning(url) else { continue }
        let months = Calendar.current.dateComponents([.month], from: date, to: now).month ?? 6
        add(url, root: root, kind: kind, note: String(months))
      case .attachments:
        if root.lastPathComponent == "Mail" && !url.pathComponents.contains("Attachments") {
          continue
        }
        guard
          let info = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
          (info.fileSize ?? 0) >= 10 << 20, let date = info.contentModificationDate,
          now.timeIntervalSince(date) > 90 * 86400
        else { continue }
        add(url, root: root, kind: kind, minimum: 10 << 20)
      case .downloads:
        guard !fm.fileExists(atPath: url.path + ".aria2") else { continue }
        add(url, root: root, kind: kind, minimum: 100 << 20)
      default: break
      }
    }
  }
  func run() {
    let home = fm.homeDirectoryForCurrentUser
    scan(home.appending(path: "Library/Caches"), .cache)
    for dir in [URL(fileURLWithPath: "/Applications"), home.appending(path: "Applications")] {
      scan(dir, .apps)
    }
    scan(home.appending(path: "Downloads"), .downloads)
    for dir in [
      "Library/Messages/Attachments", "Library/Mail",
      "Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
    ] {
      scan(home.appending(path: dir), .attachments)
    }
    scan(home.appending(path: ".Trash"), .trash)
  }
}
final class Cleaner: ObservableObject {
  @Published var items = [Candidate]()
  @Published var selected = Set<String>()
  @Published var result: (Int, Int, Bool)?
  var status: String {
    if scanning { return tr("正在扫描…", "Scanning…") }
    if busy { return tr("正在处理…", "Processing…") }
    guard let (count, skipped, processed) = result else {
      return tr("扫描本机目录，结果默认不勾选", "Items start unselected")
    }
    if count < 0 { return tr("已取消", "Cancelled") }
    return processed
      ? tr(
        "已处理 \(count) 项 · 跳过或失败 \(skipped) 项", "\(count) processed · \(skipped) skipped or failed")
      : tr("找到 \(count) 项 · 跳过 \(skipped) 个路径", "\(count) found · \(skipped) paths skipped")
  }
  @Published var busy = false
  @Published var scanning = false
  @Published var details = ""
  private var job: DispatchWorkItem?
  func cancel() { job?.cancel() }
  func start() {
    guard !busy else { return }
    busy = true
    scanning = true
    selected = []
    items = []
    details = ""

    let scan = FinderScan()
    let work = DispatchWorkItem {
      scan.run()
      let sorted = scan.items.sorted { $0.bytes > $1.bytes }
      DispatchQueue.main.async {
        let stopped = scan.cancelled()
        self.items = stopped ? [] : sorted
        self.busy = false
        self.scanning = false
        self.result = (stopped ? -1 : sorted.count, scan.skipped.count, false)
        self.details = scan.skipped.sorted().joined(separator: "\n")
        self.job = nil
      }
    }
    scan.cancelled = { [weak work] in work?.isCancelled ?? true }
    job = work
    DispatchQueue.global(qos: .utility).async(execute: work)
  }
  func apply(_ batch: [Candidate]) {
    guard !busy, !batch.isEmpty,
      batch.allSatisfy({
        selected.contains($0.id) && ($0.kind == .trash) == (batch.first?.kind == .trash)
      })
    else { return }
    busy = true

    Task.detached(priority: .userInitiated) {
      var success = Set<String>()
      var failures = [String]()
      for item in batch {
        guard item.unchanged() else {
          failures.append(item.id + tr(" · 已变化或正在运行", " · Changed or in use"))
          continue
        }
        do {
          if item.kind == .trash {
            try fm.removeItem(at: item.url)
          } else {
            let moved = try await NSWorkspace.shared.recycle([item.url])
            guard !moved.isEmpty else {
              failures.append(item.id + tr(" · 未移入废纸篓", " · Not moved to Trash"))
              continue
            }
          }
          success.insert(item.id)
        } catch { failures.append(item.id + " · " + error.localizedDescription) }
      }
      await MainActor.run { [success, failures] in
        self.items.removeAll { success.contains($0.id) }
        self.selected = []
        self.busy = false
        self.result = (success.count, failures.count, true)
        self.details = failures.joined(separator: "\n")
      }
    }
  }
}
