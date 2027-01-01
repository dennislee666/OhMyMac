import Foundation
import Darwin

// Own the filesystem-stat buffer. getmntinfo uses a process-global static buffer
// which another background scanner can invalidate before the caller copies it.
enum LocalMounts {
  static func snapshot() -> [statfs]? {
    for _ in 0..<2 {
      let count = Int(getfsstat(nil, 0, MNT_NOWAIT))
      guard count > 0, count < 8192 else { return nil }
      var storage = Array(repeating: statfs(), count: count + 32)
      let result = storage.withUnsafeMutableBufferPointer {
        getfsstat($0.baseAddress, Int32($0.count * MemoryLayout<statfs>.stride), MNT_NOWAIT)
      }
      guard result >= 0 else { return nil }
      if Int(result) < storage.count { return Array(storage.prefix(Int(result))) }
    }
    return nil
  }
  static func name(_ record: statfs) -> String {
    var name = record.f_mntonname
    return withUnsafeBytes(of: &name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
  }
  // APFS firmlinks expose Data/Users, Data/Applications etc. at their normal paths.
  static func alias(_ path: String) -> String {
    let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
    let data = "/System/Volumes/Data"
    if normalized == data { return "/" }
    if normalized.hasPrefix(data + "/") { return String(normalized.dropFirst(data.count)) }
    return normalized
  }
}

private final class CaptureBuffer: @unchecked Sendable {
  private let lock = NSLock()
  private var value = Data()
  private var failed = false
  private let limit: Int
  init(limit: Int) { self.limit = limit }
  func append(_ chunk: Data) -> Bool {
    lock.lock(); defer { lock.unlock() }
    guard !failed, chunk.count <= limit - value.count else { failed = true; return false }
    value.append(chunk); return true
  }
  func fail() { lock.lock(); failed = true; lock.unlock() }
  func result() -> Data? {
    lock.lock(); defer { lock.unlock() }
    return failed ? nil : value
  }
}
struct LocalCommandResult { let status: Int32; let data: Data }
enum LocalCommand {
  // Commands are directly executed, not interpreted by a shell. The timeout and
  // output cap prevent a stalled or noisy system helper from freezing the caller.
  static func run(_ executable: String, _ arguments: [String], timeout: Double = 5,
    outputLimit: Int = 8 * 1024 * 1024) -> LocalCommandResult? {
    guard timeout.isFinite, timeout > 0, outputLimit > 0 else { return nil }
    let process = Process(), pipe = Pipe()
    let exited = DispatchSemaphore(value: 0), drained = DispatchSemaphore(value: 0)
    let buffer = CaptureBuffer(limit: outputLimit)
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    process.terminationHandler = { _ in exited.signal() }
    let deadline = DispatchTime.now() + timeout
    do { try process.run() } catch { return nil }
    DispatchQueue.global(qos: .utility).async {
      defer { drained.signal() }
      do {
        while let chunk = try pipe.fileHandleForReading.read(upToCount: 64 * 1024), !chunk.isEmpty {
          if !buffer.append(chunk) { break }
        }
      } catch { buffer.fail() }
    }
    guard exited.wait(timeout: deadline) == .success, drained.wait(timeout: deadline) == .success else {
      if process.isRunning { process.terminate() } // only our own spawned helper, never user apps
      try? pipe.fileHandleForReading.close()
      return nil
    }
    guard let data = buffer.result() else { return nil }
    return LocalCommandResult(status: process.terminationStatus, data: data)
  }
}
