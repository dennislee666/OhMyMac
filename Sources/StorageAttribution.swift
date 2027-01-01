import Foundation
import Darwin

enum StorageAttributionCategory: String, CaseIterable, Identifiable, Hashable {
  case apps, userFiles, downloads, cachesLogs, appSupport, development, iosBackups, trash, systemOther
  var id: String { rawValue }
}

struct StorageAttributionDirectory: Identifiable, Equatable {
  let path: String
  let bytes: UInt64
  var children: [StorageAttributionDirectory] = []
  var id: String { path }
}

struct StorageAttributionCategoryTotal: Identifiable, Equatable {
  let category: StorageAttributionCategory
  let bytes: UInt64
  let largestDirectories: [StorageAttributionDirectory]
  var id: StorageAttributionCategory { category }
}

struct StorageAttributionProgress: Equatable {
  var entries = 0
  var allocatedBytes: UInt64 = 0
  var unreadableEntries = 0
}

struct StorageAttributionResult: Equatable {
  let categories: [StorageAttributionCategoryTotal]
  let allocatedBytes: UInt64
  let entries: Int
  let unreadableEntries: Int
  let skippedMounts: Int
  let skippedSymlinks: Int
  let skippedSpecial: Int
  let permissionDeniedEntries: Int
  let cancelled: Bool
  let rootReadable: Bool
}

/// Path classification is exclusive and lexically rooted in the selected data volume.
/// Every observed allocation belongs to one category and one directory group.
enum StorageAttributionClassifier {
  struct Location {
    let category: StorageAttributionCategory
    let groupDepth: Int
  }

  static func classify(_ components: [String]) -> Location {
    let p = components.map { $0.lowercased() }
    func starts(_ prefix: [String]) -> Bool { p.starts(with: prefix) }
    func at(_ category: StorageAttributionCategory, _ depth: Int) -> Location {
      Location(category: category, groupDepth: depth)
    }

    guard !p.isEmpty else { return at(.systemOther, 0) }
    if starts(["users"]), p.count >= 2 {
      let rest = Array(p.dropFirst(2))
      func user(_ prefix: [String]) -> Bool { rest.starts(with: prefix) }
      let first = rest.first ?? ""
      if first == ".trash" { return at(.trash, 3) }
      if first == "downloads" { return at(.downloads, 3) }
      if first == "applications" {
        if rest.count >= 2 && ["xcode.app", "docker.app"].contains(rest[1]) { return at(.development, 4) }
        return at(.apps, 4)
      }
      if user(["library", "application support", "mobilesync", "backup"]) { return at(.iosBackups, 6) }
      if user(["library", "developer"]) { return at(.development, 5) }
      if user(["library", "containers", "com.docker.docker"])
          || user(["library", "group containers", "group.com.docker"])
          || user(["library", "application support", "docker desktop"]) {
        return at(.development, 5)
      }
      if [".docker", ".colima", ".orbstack", ".npm", ".cargo", ".rustup", ".gradle", ".m2", ".nvm",
          ".pyenv", ".rbenv", ".cocoapods", ".conda", ".vscode"].contains(first) { return at(.development, 3) }
      if user(["library", "caches"]) || user(["library", "logs"]) { return at(.cachesLogs, 5) }
      if first == ".cache" { return at(.cachesLogs, 3) }
      if first == "library" {
        // Include ordinary app support, mail/message stores, containers, preferences etc.
        // Do not classify these as expendable caches merely due to their parent directory.
        return at(.appSupport, 5)
      }
      return at(.userFiles, 3)
    }
    if starts([".trashes"]) || starts([".trash"]) { return at(.trash, 2) }
    if starts(["applications"]) {
      if p.count >= 2 && ["xcode.app", "docker.app"].contains(p[1]) { return at(.development, 2) }
      return at(.apps, 2)
    }
    if starts(["library", "developer"]) { return at(.development, 3) }
    if starts(["opt", "homebrew"]) { return at(.development, 3) }
    if starts(["usr", "local"]) { return at(.development, 3) }
    if starts(["library", "caches"]) || starts(["library", "logs"]) { return at(.cachesLogs, 3) }
    if starts(["private", "var", "folders"]) || starts(["private", "var", "log"]) { return at(.cachesLogs, 3) }
    if starts(["library", "application support"]) || starts(["library", "containers"]) || starts(["library", "group containers"]) {
      return at(.appSupport, 3)
    }
    return at(.systemOther, min(p.count, 2))
  }
}

enum StorageAttributionScanner {
  static let defaultRoot = URL(fileURLWithPath: "/System/Volumes/Data", isDirectory: true)
  private static let maximumGroups = 2048
  private static let maximumChildGroups = 64
  private static let shownGroups = 10
  private static let shownChildren = 8

  private struct Inode: Hashable { let device: dev_t; let number: ino_t }
  private struct GroupKey: Hashable { let category: StorageAttributionCategory; let path: String }
  private final class Group {
    var bytes: UInt64 = 0
    var children: [String: UInt64] = [:]
  }

  /// Synchronous, read-only scan. Call off the main thread. Progress is throttled
  /// to at most ~4 calls/sec plus initial/final; isCancelled is consulted per entry.
  /// Uses fstatat(AT_SYMLINK_NOFOLLOW) and directory-relative openat(O_NOFOLLOW).
  /// st_blocks reflects allocated 512-byte units, not logical file lengths.
  /// APFS cloned/shared blocks, snapshots, purgeable space and unreadable paths
  /// cannot be converted into exact volume-capacity contributions by this method.
  static func scan(root: URL = defaultRoot,
                   isCancelled: () -> Bool = { false },
                   progress: (StorageAttributionProgress) -> Void = { _ in }) -> StorageAttributionResult {
    let rootPath = root.standardizedFileURL.path
    var counts = StorageAttributionProgress()
    var totals: [StorageAttributionCategory: UInt64] = [:]
    var groups: [GroupKey: Group] = [:]
    var seenHardLinks = Set<Inode>()
    var skippedMounts = 0, skippedSymlinks = 0, skippedSpecial = 0, permissionDeniedEntries = 0
    var cancelled = false, rootReadable = false
    var lastReport = ProcessInfo.processInfo.systemUptime
    var rootDevice: dev_t?
    let mountSnapshot = excludedMountPaths(rootPath: rootPath)
    let mountedPaths = mountSnapshot ?? []
    progress(counts)

    func shouldStop() -> Bool {
      if cancelled { return true }
      if isCancelled() { cancelled = true; return true }
      return false
    }
    func failed(_ error: Int32) {
      counts.unreadableEntries += 1
      if error == EACCES || error == EPERM { permissionDeniedEntries += 1 }
    }
    func tick() {
      guard counts.entries % 256 == 0 else { return }
      let now = ProcessInfo.processInfo.systemUptime
      if now - lastReport >= 0.25 { lastReport = now; progress(counts) }
    }
    func add(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
      let (sum, overflow) = lhs.addingReportingOverflow(rhs)
      return overflow ? UInt64.max : sum
    }
    func path(_ components: ArraySlice<String>) -> String {
      components.isEmpty ? rootPath : rootPath + "/" + components.joined(separator: "/")
    }

    func account(_ info: stat, components: [String], directory: Bool) {
      guard info.st_blocks >= 0, UInt64(info.st_blocks) <= UInt64.max / 512 else { failed(EOVERFLOW); return }
      if !directory && info.st_nlink > 1 {
        let id = Inode(device: info.st_dev, number: info.st_ino)
        guard seenHardLinks.insert(id).inserted else { return }
      }
      let allocated = UInt64(info.st_blocks) * 512
      let location = StorageAttributionClassifier.classify(components)
      counts.allocatedBytes = add(counts.allocatedBytes, allocated)
      totals[location.category] = add(totals[location.category] ?? 0, allocated)

      let directories = directory ? components : Array(components.dropLast())
      let depth = min(location.groupDepth, directories.count)
      let groupPath = path(directories.prefix(depth))
      var key = GroupKey(category: location.category, path: groupPath)
      if groups[key] == nil && groups.count >= maximumGroups {
        // Aggregate excess groups without retaining every path (bounded memory).
        key = GroupKey(category: location.category, path: rootPath + "/…")
      }
      let group = groups[key] ?? Group()
      group.bytes = add(group.bytes, allocated)
      if key.path == groupPath && directories.count > depth {
        var childPath = path(directories.prefix(depth + 1))
        if group.children[childPath] == nil && group.children.count >= maximumChildGroups {
          childPath = groupPath + "/…"
        }
        group.children[childPath] = add(group.children[childPath] ?? 0, allocated)
      }
      groups[key] = group
    }

    // A directory descriptor is opened only after comparing device and inode to
    // its no-follow metadata; a concurrent symlink/directory swap is not followed.
    func visit(_ fd: Int32, _ info: stat, _ components: [String]) {
      guard !shouldStop() else { close(fd); return }
      guard let directory = fdopendir(fd) else { let error = errno; close(fd); failed(error); return }
      defer { closedir(directory) }
      if components.isEmpty { rootReadable = true }
      counts.entries += 1
      account(info, components: components, directory: true)
      tick()
      while !shouldStop() {
        errno = 0
        guard let entry = readdir(directory) else {
          if errno != 0 { failed(errno) }
          break
        }
        let name = withUnsafePointer(to: &entry.pointee.d_name) {
          $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
        }
        if name == "." || name == ".." { continue }
        let child = components + [name]
        // Standard mount directories and mount locations can house devices such
        // as NAS shares. Never open them or stat a known mount's mounted root.
        if mountedPaths.contains(path(child[...])) || (rootPath == defaultRoot.path && child.count == 1 && ["Volumes", "Network", "automount"].contains(name)) {
          skippedMounts += 1; continue
        }
        var childInfo = stat()
        guard fstatat(fd, name, &childInfo, AT_SYMLINK_NOFOLLOW) == 0 else { failed(errno); continue }
        let kind = childInfo.st_mode & S_IFMT
        if kind == S_IFLNK { skippedSymlinks += 1; continue }
        guard childInfo.st_dev == rootDevice else { skippedMounts += 1; continue }
        if kind == S_IFDIR {
          guard child.count < 256 else { failed(ELOOP); continue }
          let next = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
          guard next >= 0 else { failed(errno); continue }
          var actual = stat()
          guard fstat(next, &actual) == 0 else { let error = errno; close(next); failed(error); continue }
          guard actual.st_dev == rootDevice, actual.st_ino == childInfo.st_ino else { close(next); skippedMounts += 1; continue }
          visit(next, actual, child)
        } else if kind == S_IFREG {
          counts.entries += 1
          account(childInfo, components: child, directory: false)
          tick()
        } else { skippedSpecial += 1 }
      }
    }

    if mountSnapshot == nil { failed(EIO) }
    if mountSnapshot != nil && !shouldStop() {
      let fd = open(rootPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      if fd < 0 { failed(errno) }
      else {
        var info = stat()
        if fstat(fd, &info) != 0 { let error = errno; close(fd); failed(error) }
        else {
          var filesystem = statfs()
          if fstatfs(fd, &filesystem) != 0 { let error = errno; close(fd); failed(error) }
          else if filesystem.f_flags & UInt32(MNT_LOCAL) == 0 {
            close(fd); skippedMounts += 1
          } else {
            rootDevice = info.st_dev
            visit(fd, info, [])
          }
        }
      }
    }
    let categories = StorageAttributionCategory.allCases.map { category in
      let ranked = groups.filter { $0.key.category == category && $0.value.bytes > 0 }.sorted {
        $0.value.bytes != $1.value.bytes ? $0.value.bytes > $1.value.bytes : $0.key.path < $1.key.path
      }.prefix(shownGroups).map { key, group in
        let children = group.children.filter { $0.value > 0 }.sorted {
          $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key
        }.prefix(shownChildren).map { StorageAttributionDirectory(path: $0.key, bytes: $0.value) }
        return StorageAttributionDirectory(path: key.path, bytes: group.bytes, children: children)
      }
      return StorageAttributionCategoryTotal(category: category, bytes: totals[category] ?? 0, largestDirectories: ranked)
    }
    progress(counts)
    return StorageAttributionResult(categories: categories, allocatedBytes: counts.allocatedBytes, entries: counts.entries,
      unreadableEntries: counts.unreadableEntries, skippedMounts: skippedMounts, skippedSymlinks: skippedSymlinks,
      skippedSpecial: skippedSpecial, permissionDeniedEntries: permissionDeniedEntries, cancelled: cancelled, rootReadable: rootReadable)
  }

  private static func excludedMountPaths(rootPath: String) -> Set<String>? {
    // MNT_NOWAIT copies cached mount information without a network round trip.
    guard let mounts = LocalMounts.snapshot() else { return nil }
    var paths = Set<String>()
    for record in mounts {
      let normalized = URL(fileURLWithPath: LocalMounts.name(record)).standardizedFileURL.path
      if normalized.hasPrefix(rootPath + "/") { paths.insert(normalized) }
      if rootPath == defaultRoot.path && normalized != "/" && !normalized.hasPrefix("/System/Volumes/") {
        paths.insert(rootPath + normalized)
      }
    }
    return paths
  }
}
