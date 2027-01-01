import Foundation
import Metal

struct VolumeUsage {
  let capacity, available: UInt64
  let format: String
  var used: UInt64? { capacity > 0 && available <= capacity ? capacity - available : nil }
  var percentUsed: Double? { used.map { 100 * Double($0) / Double(capacity) } }
  static func read(_ root: URL = URL(fileURLWithPath: "/System/Volumes/Data")) -> VolumeUsage {
    let stats = try? root.resourceValues(forKeys: [
      .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeLocalizedFormatDescriptionKey,
    ])
    return VolumeUsage(capacity: UInt64(max(0, stats?.volumeTotalCapacity ?? 0)),
      available: stats?.volumeAvailableCapacity.map { UInt64(max(0, $0)) } ?? .max,
      format: stats?.volumeLocalizedFormatDescription ?? tr("无法获取", "Unavailable"))
  }
}
struct Hardware {
  static func text(_ key: String) -> String? {
    var length = 0
    guard sysctlbyname(key, nil, &length, nil, 0) == 0, length > 0 else { return nil }
    var value = [CChar](repeating: 0, count: length + 1)
    guard sysctlbyname(key, &value, &length, nil, 0) == 0 else { return nil }
    return String(cString: value)
  }
  static func number(_ key: String) -> Int? {
    var v: Int32 = 0
    var n = MemoryLayout<Int32>.size
    guard sysctlbyname(key, &v, &n, nil, 0) == 0 else { return nil }
    return Int(v)
  }
  static func properties(_ path: String, _ args: [String]) -> [String: Any] {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return [:] }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { return [:] }
    if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { return json }
    return (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
      ?? [:]
  }
  static func storage(_ n: UInt64) -> String {
    String(format: "%.1f GB", Double(n) / 1e9)
  }
  let name, model, chip, cores, arch, gpu, system, build, kernel, drives, format: String
  let capacity, available: UInt64
  var used: UInt64? { capacity > 0 && available <= capacity ? capacity - available : nil }
  init() {
    let unknown = tr("无法获取", "Unavailable")
    let profile = Self.properties(
      "/usr/sbin/system_profiler", ["SPHardwareDataType", "-json", "-timeout", "8"])
    let entry = (profile["SPHardwareDataType"] as? [[String: Any]])?.first
    name = entry?["machine_name"] as? String ?? "Mac"
    model = Self.text("hw.model") ?? unknown
    chip = Self.text("machdep.cpu.brand_string") ?? unknown
    let arm = Self.number("hw.optional.arm64") == 1
    arch = arm ? "Apple Silicon · arm64" : "Intel · x86_64"
    let threads = ProcessInfo.processInfo.processorCount
    if let p = Self.number("hw.perflevel0.physicalcpu"),
      let e = Self.number("hw.perflevel1.physicalcpu"), arm
    {
      cores = tr("\(p) 性能核 + \(e) 能效核 · \(threads) 线程", "\(p)P + \(e)E · \(threads) threads")
    } else if let count = Self.number("hw.physicalcpu") {
      cores = tr("\(count) 个物理核心 · \(threads) 线程", "\(count) cores · \(threads) threads")
    } else {
      cores = tr("\(threads) 个逻辑核心", "\(threads) logical cores")
    }
    let devices = MTLCopyAllDevices().map(\.name)
    gpu = devices.isEmpty ? unknown : devices.joined(separator: " / ")
    let v = ProcessInfo.processInfo.operatingSystemVersion
    system = "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    build = Self.text("kern.osversion") ?? unknown
    kernel = Self.text("kern.osrelease").map { "Darwin " + $0 } ?? unknown
    let list = Self.properties("/usr/sbin/diskutil", ["list", "-plist", "internal", "physical"])
    var names = [String]()
    for disk in list["WholeDisks"] as? [String] ?? [] {
      let props = Self.properties("/usr/sbin/diskutil", ["info", "-plist", disk])
      guard let device = props["MediaName"] as? String else { continue }
      let bytes = (props["TotalSize"] as? NSNumber)?.uint64Value
      names.append(device + (bytes.map { " · " + Self.storage($0) } ?? ""))
    }
    drives = names.isEmpty ? unknown : names.joined(separator: " / ")
    let volume = VolumeUsage.read()
    capacity = volume.capacity
    available = volume.available
    format = volume.format
  }
}
