import AppKit
import CoreServices

enum Kind: CaseIterable {
  case downloads, largeFiles, cache, apps, attachments, trash
  var title: String {
    switch self {
    case .downloads: return tr("旧下载", "Old downloads")
    case .largeFiles: return tr("闲置大文件", "Old large files")
    case .cache: return tr("大缓存", "Web caches")
    case .apps: return tr("程序", "Apps")
    case .attachments: return tr("大附件", "Attachments")
    case .trash: return tr("垃圾箱", "Trash")
    }
  }
  var icon: String {
    switch self {
    case .downloads: return "arrow.down.circle"
    case .largeFiles: return "doc.zipper"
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
        "下载中至少 100 MiB、超过 90 天且无近期使用记录的完整文件。",
        "Complete downloads ≥ 100 MiB, at least 90 days old, with no recorded recent use.")
    case .largeFiles:
      return tr("桌面、文稿和媒体目录中至少 100 MiB、Spotlight 记录超过 90 天未打开的普通文件。", "Regular files ≥ 100 MiB in standard personal folders with Spotlight last use over 90 days ago.")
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
    if NSWorkspace.shared.runningApplications.contains(where: {
      $0.bundleIdentifier == bundleID || $0.bundleIdentifier?.hasPrefix(bundleID + ".") == true
    }) { return true }
    let prefix = ["Chrome": "Google Chrome", "Edge": "Microsoft Edge", "Brave": "Brave Browser"][name] ?? name
    return prefix.withCString { processPrefixRunning($0) != 0 }
  }
}

func lastUsed(_ url: URL) -> Date? {
  guard let item = MDItemCreate(nil, url.path as CFString) else { return nil }
  return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
}
func addedDate(_ url: URL) -> Date? {
  guard let item = MDItemCreate(nil, url.path as CFString) else { return nil }
  return MDItemCopyAttribute(item, kMDItemDateAdded) as? Date
}
struct FileAge {
  let days: Int
  enum Basis: String { case usage, added, modified }
  let basis: Basis
  var storage: String { basis.rawValue + ":" + String(days) }
  static func decode(_ value: String) -> FileAge? {
    let pieces = value.split(separator: ":")
    guard pieces.count == 2, let basis = Basis(rawValue: String(pieces[0])),
      let days = Int(pieces[1]), days >= 90 else { return nil }
    return FileAge(days: days, basis: basis)
  }
  var label: String {
    switch basis {
    case .usage: return tr("最后打开距今 \(days) 天", "Last opened \(days)d ago")
    case .added: return tr("加入下载目录距今 \(days) 天", "Added to Downloads \(days)d ago")
    case .modified: return tr("创建/修改距今 \(days) 天（未确认打开记录）", "Created/modified \(days)d ago; use unknown")
    }
  }
  static func evaluate(used: Date?, added: Date?, modified: Date?, created: Date?, downloads: Bool, now: Date) -> FileAge? {
    let limit = now.addingTimeInterval(-90 * 86400)
    guard let modified, modified < limit, used.map({ $0 < limit }) ?? true else { return nil }
    let date: Date
    let basis: Basis
    if let used { date = used; basis = .usage }
    else if downloads, let added { date = added; basis = .added }
    else if downloads, let created { date = max(created, modified); basis = .modified }
    else { return nil }
    guard date < limit, !downloads || added.map({ $0 < limit }) != false else { return nil }
    return FileAge(days: Int(now.timeIntervalSince(date) / 86400), basis: basis)
  }
}
func fileAge(_ url: URL, downloads: Bool, now: Date, use: Date?, added: Date?) -> FileAge? {
  guard let r = try? url.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey]) else { return nil }
  return FileAge.evaluate(used: use, added: added, modified: r.contentModificationDate,
    created: r.creationDate, downloads: downloads, now: now)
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
// Scans and actions stay on the root's local mount. Reject a mounted subtree
// before enumerating it and recheck immediately before a user-authorized removal.
struct LocalCleanupScope {
  let root: URL
  let device: dev_t
  private let mounts: [String]
  init?(root: URL, fixtureMounts: [String]? = nil) {
    guard let snapshot = LocalMounts.snapshot() else { return nil }
    let path = LocalMounts.alias(root.path)
    let covering = snapshot.filter {
      let mount = LocalMounts.alias(LocalMounts.name($0))
      return mount == "/" || path == mount || path.hasPrefix(mount + "/")
    }.max { LocalMounts.alias(LocalMounts.name($0)).count < LocalMounts.alias(LocalMounts.name($1)).count }
    guard let covering, covering.f_flags & UInt32(MNT_LOCAL) != 0,
      let identity = Identity(root), root.resolvingSymlinksInPath().path == root.path
      else { return nil }
    self.root = root
    device = identity.dev
    mounts = (fixtureMounts ?? snapshot.map(LocalMounts.name)).map(LocalMounts.alias)
      .filter { $0.hasPrefix(path == "/" ? "/" : path + "/") && $0 != path }
  }
  func contains(_ url: URL) -> Bool {
    let base = LocalMounts.alias(root.path), path = LocalMounts.alias(url.path)
    guard path == base || path.hasPrefix(base == "/" ? "/" : base + "/"),
      !mounts.contains(where: { path == $0 || path.hasPrefix($0 + "/") }),
      Identity(url)?.dev == device,
      url.resolvingSymlinksInPath().path == url.path else { return false }
    return true
  }
  func containsTree(_ url: URL) -> Bool {
    let path = LocalMounts.alias(url.path)
    return contains(url) && !mounts.contains { $0.hasPrefix(path + "/") }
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
    case .downloads, .largeFiles: return FileAge.decode(detail)?.label ?? (detail.isEmpty ? tr("文件 ≥ 100 MiB", "File ≥ 100 MiB") : detail)
    case .cache: return tr("\(detail) · 可重建网页缓存", "\(detail) · Web cache")
    case .apps: return tr("已 \(detail) 个月未使用", "Unused for \(detail) months")
    case .attachments: return tr("大附件 · 超过 90 天未修改", "Large · Unchanged > 90d")
    case .trash: return tr("已移入废纸篓", "Moved to Trash")
    }
  }
  var source: String {
    switch kind {
    case .downloads: return tr("下载", "Downloads")
    case .largeFiles: return tr("闲置大文件", "Old large file")
    case .apps: return tr("程序", "Apps")
    case .cache: return tr("缓存", "Cache")
    case .trash: return tr("垃圾箱", "Trash")
    case .attachments:
      return root.pathComponents.contains("Messages") ? tr("信息附件", "Messages") : tr("邮件附件", "Mail")
    }
  }
  var advice: String {
    switch kind {
    case .downloads, .largeFiles:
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
      let scope = LocalCleanupScope(root: root), scope.containsTree(url),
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
    if kind == .attachments {
      guard let v = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
        let modified = v.contentModificationDate,
        Date().timeIntervalSince(modified) > 90 * 86400,
        lastUsed(url).map({ Date().timeIntervalSince($0) > 90 * 86400 }) ?? true else { return false }
    }
    if kind == .downloads || kind == .largeFiles {
      let download = kind == .downloads
      return !fm.fileExists(atPath: path + ".aria2") &&
        fileAge(url, downloads: download, now: Date(), use: lastUsed(url), added: addedDate(url)) != nil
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
  var added: (URL) -> Date? = addedDate
  var appRunning: (URL) -> Bool = runningApp
  var browserRunning: (WebCache) -> Bool = { $0.running }
  let now = Date()
  // Chromium simple cache files have hashed names. Unknown content invalidates the whole entry.
  func cacheSize(_ dir: URL) -> UInt64? {
    guard let scope = LocalCleanupScope(root: dir), scope.containsTree(dir),
      dir.resolvingSymlinksInPath().path == dir.path, Identity(dir) != nil,
      let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys))
    else { return nil }
    var total: UInt64 = 0
    var index = false
    for file in files {
      guard !cancelled(), scope.contains(file), let v = try? file.resourceValues(forKeys: keys), v.isSymbolicLink == false
      else { return nil }
      if file.lastPathComponent == "index-dir" && v.isDirectory == true {
        guard
          let children = try? fm.contentsOfDirectory(
            at: file, includingPropertiesForKeys: Array(keys)),
          children.allSatisfy({ child in
            guard scope.contains(child), child.lastPathComponent == "the-real-index",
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
  func scanWebCaches(_ root: URL, scope: LocalCleanupScope) {
    for browser in WebCache.browsers where !browserRunning(browser) {
      let vendor = root.appending(path: browser.vendor)
      guard scope.contains(vendor) else { continue }
      for profile in children(vendor) {
        if cancelled() { return }
        let url = profile.appending(path: "Cache/Cache_Data")
        guard scope.containsTree(url), WebCache.match(url, root: root) != nil, let identity = Identity(url),
          let bytes = cacheSize(url), !browserRunning(browser)
        else { continue }
        items.append(
          Candidate(
            url: url, root: root, kind: .cache, bytes: bytes,
            detail: browser.name, identity: identity))
      }
    }
  }
  func add(_ url: URL, root: URL, kind: Kind, note: String = "", minimum: Int = 0, scope: LocalCleanupScope? = nil) {
    guard let scope = scope ?? LocalCleanupScope(root: root), scope.containsTree(url), !cancelled(), let info = try? url.resourceValues(forKeys: keys),
      info.isSymbolicLink != true, let identity = Identity(url),
      url.resolvingSymlinksInPath().path == url.path
    else { return }
    var bytes = UInt64(info.fileSize ?? 0)
    if info.isDirectory == true {
      guard minimum == 0, let iterator = tree(url) else { return }
      bytes = 0
      for case let child as URL in iterator {
        if cancelled() { return }
        guard scope.contains(child) else { iterator.skipDescendants(); continue }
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
    guard !cancelled() else { return }
    guard let scope = LocalCleanupScope(root: root) else { skipped.insert(root.path); return }
    if kind == .cache {
      scanWebCaches(root, scope: scope)
      return
    }
    if kind == .trash {
      for child in children(root) where child.lastPathComponent != ".DS_Store" {
        if cancelled() { return }
        add(child, root: root, kind: kind, scope: scope)
      }
      return
    }
    guard let iterator = tree(root, packages: false) else { return }
    for case let url as URL in iterator {
      if cancelled() { return }
      guard scope.contains(url) else { iterator.skipDescendants(); continue }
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
        add(url, root: root, kind: kind, note: String(months), scope: scope)
      case .attachments:
        if root.lastPathComponent == "Mail" && !url.pathComponents.contains("Attachments") {
          continue
        }
        guard
          let info = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
          (info.fileSize ?? 0) >= 10 << 20, let date = info.contentModificationDate,
          now.timeIntervalSince(date) > 90 * 86400,
          usage(url).map({ now.timeIntervalSince($0) > 90 * 86400 }) ?? true
        else { continue }
        add(url, root: root, kind: kind, minimum: 10 << 20, scope: scope)
      case .downloads, .largeFiles:
        guard !fm.fileExists(atPath: url.path + ".aria2"),
          let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
          info.isRegularFile == true, (info.fileSize ?? 0) >= 100 << 20,
          let age = fileAge(url, downloads: kind == .downloads, now: now, use: usage(url), added: added(url))
        else { continue }
        add(url, root: root, kind: kind, note: age.storage, minimum: 100 << 20, scope: scope)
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
    for dir in ["Desktop", "Documents", "Movies", "Music", "Pictures"] { scan(home.appending(path: dir), .largeFiles) }
    for dir in [
      "Library/Messages/Attachments", "Library/Mail",
      "Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
    ] {
      scan(home.appending(path: dir), .attachments)
    }
    scan(home.appending(path: ".Trash"), .trash)
  }
}
// Quick Clean has a narrower authorization than manual cleanup. The cache is isolated
// by an atomic same-parent rename before permanent removal, so a restarted browser
// cannot recreate or write into the original directory while it is being removed.
enum QuickCacheRemoval {
  static func remove(_ item: Candidate, approvedRoot: URL,
    isRunning: (WebCache) -> Bool = { $0.running }) throws {
    struct Rejected: LocalizedError {
      let reason: String
      var errorDescription: String? { reason }
    }
    let path = item.url.standardizedFileURL.path
    guard item.kind == .cache, item.root.standardizedFileURL == approvedRoot.standardizedFileURL,
      let scope = LocalCleanupScope(root: approvedRoot), scope.containsTree(item.url),
      approvedRoot.resolvingSymlinksInPath().path == approvedRoot.path,
      let browser = WebCache.match(item.url, root: approvedRoot),
      path == item.url.resolvingSymlinksInPath().path,
      Identity(item.url) == item.identity, !isRunning(browser),
      FinderScan().cacheSize(item.url) != nil, !isRunning(browser),
      Identity(item.url) == item.identity
    else { throw Rejected(reason: tr("缓存已变化、无法验证或浏览器仍在运行", "Cache changed, unverified or browser running")) }
    let isolated = item.url.deletingLastPathComponent().appending(path: ".OhMyMac-cache-" + UUID().uuidString)
    try fm.moveItem(at: item.url, to: isolated)
    do {
      guard let id = Identity(isolated), id.dev == item.identity.dev, id.inode == item.identity.inode,
        FinderScan().cacheSize(isolated) != nil, !isRunning(browser),
        Identity(isolated) == id
      else { throw Rejected(reason: tr("隔离后的缓存无法核实", "Isolated cache could not be verified")) }
      try fm.removeItem(at: isolated)
    } catch {
      // Never overwrite a newly created cache. If rollback is blocked, tell the user where
      // the isolated directory remains; do not delete or merge an unverified replacement.
      if fm.fileExists(atPath: isolated.path) {
        if !fm.fileExists(atPath: item.url.path) {
          do { try fm.moveItem(at: isolated, to: item.url) }
          catch { throw Rejected(reason: tr("未完成清理，隔离目录保留：", "Cleanup incomplete, isolated folder retained: ") + isolated.path) }
        } else {
          throw Rejected(reason: tr("未完成清理，隔离目录保留：", "Cleanup incomplete, isolated folder retained: ") + isolated.path)
        }
      }
      throw error
    }
  }
}
final class Cleaner: ObservableObject {
  private let previewOnly: Bool
  init(previewOnly: Bool = false) { self.previewOnly = previewOnly }
  @Published var items = [Candidate]()
  @Published var selected = Set<String>()
  @Published var result: (Int, Int, Bool)?
  var status: String {
    if scanning { return tr("正在扫描并清理安全缓存…", "Scanning and clearing verified caches…") }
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
  @Published var spaceReport = ""
  static func automatic(_ items: [Candidate]) -> [Candidate] {
    items.filter { $0.kind == .cache }
  }
  struct AutomaticResult {
    let removed: Set<String>
    let failed: [String]
    let remaining: [Candidate]
  }
  // Only the allowlisted cache category may reach the strict removal validator.
  // All other candidates remain review-only, even if a caller supplies a mixed scan.
  static func executeAutomatic(_ candidates: [Candidate], stopped: () -> Bool,
    remove: (Candidate) throws -> Void) -> AutomaticResult {
    var removed = Set<String>()
    var failed = [String]()
    for item in automatic(candidates) {
      guard !stopped() else { break }
      do { try remove(item); removed.insert(item.id) }
      catch { failed.append(item.id + " · " + error.localizedDescription) }
    }
    return AutomaticResult(removed: removed, failed: failed,
      remaining: candidates.filter { !removed.contains($0.id) }.sorted { $0.bytes > $1.bytes })
  }
  private var job: DispatchWorkItem?
  func cancel() { job?.cancel() }
  // One explicit click scans the local categories and removes only fully verified
  // closed-browser web caches. Downloads, apps, attachments and Trash are never automatic.
  func quickClean() {
    guard !busy else { return }
    if previewOnly {
      let outcome = Self.executeAutomatic(items, stopped: { false }, remove: { _ in })
      items = outcome.remaining
      selected = []
      result = (outcome.removed.count, 0, true)
      spaceReport = tr("模拟：安全缓存已清理，其余建议未勾选。", "Fixture: safe cache cleared, other suggestions unchecked.")
      return
    }
    busy = true
    scanning = true
    selected = []
    items = []
    details = ""
    spaceReport = ""
    result = nil
    let scan = FinderScan()
    let work = DispatchWorkItem {
      scan.run()
      let before = VolumeUsage.read()
      let root = fm.homeDirectoryForCurrentUser.appending(path: "Library/Caches")
      let automatic = Self.executeAutomatic(scan.items, stopped: scan.cancelled) { item in
        try QuickCacheRemoval.remove(item, approvedRoot: root)
      }
      let after = VolumeUsage.read()
      let stopped = scan.cancelled()
      let failures = scan.skipped.sorted() + automatic.failed
      let remaining = automatic.remaining
      let report: String
      if before.used != nil, after.used != nil {
        report = tr("已自动永久清除 \(automatic.removed.count) 项安全缓存。可用空间：\(Hardware.storage(before.available)) → \(Hardware.storage(after.available))。其余建议未勾选，请核对后确认。",
          "Automatically cleared \(automatic.removed.count) verified caches. Free space: \(Hardware.storage(before.available)) → \(Hardware.storage(after.available)). Other suggestions are unchecked; review and confirm.")
      } else {
        report = tr("已自动永久清除 \(automatic.removed.count) 项安全缓存，容量无法核实。其余建议未勾选。",
          "Automatically cleared \(automatic.removed.count) verified caches; capacity unavailable. Other suggestions are unchecked.")
      }
      DispatchQueue.main.async {
        guard self.job != nil else { return }
        self.items = remaining
        self.selected = []
        self.busy = false
        self.scanning = false
        self.result = (automatic.removed.count, failures.count, true)
        self.details = failures.joined(separator: "\n")
        self.spaceReport = (stopped ? tr("已停止，以下为部分结果。", "Stopped; partial results. ") : "") + report
        self.job = nil
      }
    }
    scan.cancelled = { [weak work] in work?.isCancelled ?? true }
    job = work
    DispatchQueue.global(qos: .utility).async(execute: work)
  }
  func apply(_ batch: [Candidate]) {
    guard !previewOnly, !busy, !batch.isEmpty,
      batch.allSatisfy({
        selected.contains($0.id) && ($0.kind == .trash) == (batch.first?.kind == .trash)
      })
    else { return }
    busy = true

    Task.detached(priority: .userInitiated) {
      let before = VolumeUsage.read()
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
      let after = VolumeUsage.read()
      let report: String
      if before.used != nil, after.used != nil {
        report = tr("启动数据卷实际可用：\(Hardware.storage(before.available)) → \(Hardware.storage(after.available))。系统同时活动；入废纸篓不等于释放空间。",
          "Startup free space measured: \(Hardware.storage(before.available)) → \(Hardware.storage(after.available)). Other system activity may affect readings; moving to Trash does not reclaim space.")
      } else { report = tr("容量无法核实；不报告释放量。", "Capacity unavailable; reclaimed space not reported.") }
      await MainActor.run { [success, failures] in
        self.items.removeAll { success.contains($0.id) }
        self.selected = []
        self.busy = false
        self.result = (success.count, failures.count, true)
        self.details = failures.joined(separator: "\n")
        self.spaceReport = report
      }
    }
  }
}
