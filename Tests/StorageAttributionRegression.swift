import Foundation
import Darwin

func storageAttributionRegression() throws {
  let fm = FileManager.default
  let sandbox = fm.temporaryDirectory.appendingPathComponent("OhMyMacStorageFixture-" + UUID().uuidString)
  let root = sandbox.appendingPathComponent("Data")
  try fm.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: sandbox) }
  let paths = [
    "Applications/Sample.app/Contents/body",
    "Users/sample/Documents/paper",
    "Users/sample/Downloads/archive",
    "Users/sample/Library/Caches/sample/cache",
    "Users/sample/Library/Application Support/sample/store",
    "Users/sample/Library/Application Support/MobileSync/Backup/sample/backup",
    "Users/sample/.Trash/sample",
    "opt/homebrew/Cellar/sample/tool",
    "private/var/db/sample",
  ]
  var directories = Set<String>([root.path])
  for item in paths {
    let url = root.appendingPathComponent(item)
    let parent = url.deletingLastPathComponent()
    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
    var current = parent
    while current.path != root.path {
      directories.insert(current.path)
      current = current.deletingLastPathComponent()
    }
    try Data(repeating: 0x5A, count: 128 * 1024).write(to: url)
  }

  let original = root.appendingPathComponent(paths[1])
  let duplicate = root.appendingPathComponent("Users/sample/Documents/second-link")
  precondition(link(original.path, duplicate.path) == 0)
  let sparse = root.appendingPathComponent("Users/sample/Documents/sparse")
  let sparseFD = open(sparse.path, O_CREAT | O_WRONLY | O_EXCL, 0o600)
  precondition(sparseFD >= 0)
  precondition(ftruncate(sparseFD, 16 * 1024 * 1024) == 0)
  close(sparseFD)

  let outside = sandbox.appendingPathComponent("outside")
  try Data(repeating: 0xAB, count: 512 * 1024).write(to: outside)
  try fm.createSymbolicLink(at: root.appendingPathComponent("outside-link"), withDestinationURL: outside)
  try fm.createSymbolicLink(at: root.appendingPathComponent("loop"), withDestinationURL: root)
  let fifo = root.appendingPathComponent("special")
  precondition(mkfifo(fifo.path, 0o600) == 0)

  func blocks(_ path: String) -> UInt64 {
    var info = stat()
    precondition(lstat(path, &info) == 0)
    return UInt64(info.st_blocks) * 512
  }
  let fileTotal = paths.map { blocks(root.appendingPathComponent($0).path) }.reduce(0, +)
  let directoryTotal = directories.map(blocks).reduce(0, +)
  let expected = fileTotal + directoryTotal + blocks(sparse.path)
  var reports: [StorageAttributionProgress] = []
  let result = StorageAttributionScanner.scan(root: root, progress: { reports.append($0) })
  precondition(result.rootReadable && !result.cancelled && result.unreadableEntries == 0)
  precondition(result.allocatedBytes == expected)
  precondition(result.categories.map(\.bytes).reduce(0, +) == result.allocatedBytes)
  precondition(result.skippedSymlinks == 2 && result.skippedSpecial == 1)
  precondition(reports.first?.entries == 0 && reports.last?.allocatedBytes == expected)
  for category in StorageAttributionCategory.allCases {
    let line = result.categories.first(where: { $0.category == category })!
    precondition(line.bytes > 0, "fixture missing category \(category)")
    precondition(line.largestDirectories.count <= 10)
    precondition(line.largestDirectories.map(\.bytes).reduce(0, +) <= line.bytes)
    precondition(line.largestDirectories.allSatisfy {
      $0.children.count <= 8 && $0.children.map(\.bytes).reduce(0, +) <= $0.bytes
    })
  }

  let missing = StorageAttributionScanner.scan(root: sandbox.appendingPathComponent("not-present"))
  precondition(missing.allocatedBytes == 0 && !missing.rootReadable && missing.unreadableEntries > 0)
  let forbidden = root.appendingPathComponent("denied")
  try fm.createDirectory(at: forbidden, withIntermediateDirectories: true)
  try Data([1, 2, 3]).write(to: forbidden.appendingPathComponent("hidden"))
  precondition(chmod(forbidden.path, 0) == 0)
  defer { _ = chmod(forbidden.path, 0o700) }
  let denied = StorageAttributionScanner.scan(root: root)
  if geteuid() != 0 { precondition(denied.permissionDeniedEntries > 0 && denied.unreadableEntries > 0) }

  var checks = 0
  let cancelled = StorageAttributionScanner.scan(root: root, isCancelled: { checks += 1; return checks > 4 })
  precondition(cancelled.cancelled && cancelled.entries < result.entries)
  let initialCancellation = StorageAttributionScanner.scan(root: root, isCancelled: { true })
  precondition(initialCancellation.cancelled && initialCancellation.entries == 0)
  print("Storage attribution regression: read-only allocated blocks, sparse files, hard links, symlink/special exclusion, category totals and bounded directory summaries, denied/missing root, progress and cancellation passed")
}
