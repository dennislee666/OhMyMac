import Foundation
import Combine
import IOKit
import IOKit.ps

struct DeviceBattery: Equatable {
  enum Presence: Equatable { case present, absent, unknown }
  let presence: Presence
  let chargePercent: Double?
  let capacityHealthPercent: Double?
  let charging: Bool?
  let onAC: Bool?
  let health: String?
  let condition: String?
  let cycles: Int?
  static let absent = DeviceBattery(presence: .absent, chargePercent: nil, capacityHealthPercent: nil, charging: nil, onAC: nil, health: nil, condition: nil, cycles: nil)
  static let unknown = DeviceBattery(presence: .unknown, chargePercent: nil, capacityHealthPercent: nil, charging: nil, onAC: nil, health: nil, condition: nil, cycles: nil)

  static func interpret(sources: [[String: Any]]?, smart: [String: Any]?) -> DeviceBattery {
    guard let sources else { return .unknown }
    let internalSources = sources.filter { ($0[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType }
    guard !internalSources.isEmpty else { return sources.contains { $0[kIOPSTypeKey] == nil } ? .unknown : .absent }
    let present = internalSources.filter { ($0[kIOPSIsPresentKey] as? Bool) != false }
    guard !present.isEmpty else { return .absent }
    // Do not combine multiple packs or manufacture readings from unrelated UPS units.
    guard present.count == 1, let battery = present.first else { return .unknown }
    let maxCharge = battery[kIOPSMaxCapacityKey] as? NSNumber
    let current = battery[kIOPSCurrentCapacityKey] as? NSNumber
    guard battery[kIOPSIsPresentKey] as? Bool == true || (maxCharge?.doubleValue ?? 0) > 0 else { return .unknown }
    var charge: Double?
    if let max = maxCharge?.doubleValue, max.isFinite, max > 0, let now = current?.doubleValue,
      now.isFinite, now >= 0, now <= max { charge = 100 * now / max }
    let state = battery[kIOPSPowerSourceStateKey] as? String
    let ac: Bool? = state == kIOPSACPowerValue ? true : (state == kIOPSBatteryPowerValue ? false : nil)
    var capacity: Double?, cycles: Int?
    // Capacity keys in the Apple battery driver must be same raw units; never divide
    // normalized MaxCapacity (often 0...100) by DesignCapacity.
    if smart?["BatteryInstalled"] as? Bool == true {
      if let design = (smart?["DesignCapacity"] as? NSNumber)?.doubleValue,
        let raw = (smart?["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue,
        raw.isFinite, design.isFinite, design > 100, raw > 0,
        raw / design <= 1.3 { capacity = 100 * raw / design }
      if let count = (smart?["CycleCount"] as? NSNumber)?.intValue, count >= 0, count < 100_000 { cycles = count }
    }
    return DeviceBattery(presence: .present, chargePercent: charge, capacityHealthPercent: capacity,
      charging: battery[kIOPSIsChargingKey] as? Bool, onAC: ac,
      health: battery[kIOPSBatteryHealthKey] as? String,
      condition: battery[kIOPSBatteryHealthConditionKey] as? String, cycles: cycles)
  }

  static func read() -> DeviceBattery {
    guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
    else { return .unknown }
    let descriptions = sources.compactMap {
      IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any]
    }
    guard descriptions.count == sources.count else { return .unknown }
    let initial = interpret(sources: descriptions, smart: nil)
    guard initial.presence == .present else { return initial }
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"), &iterator) == KERN_SUCCESS
    else { return initial }
    defer { IOObjectRelease(iterator) }
    var packs: [[String: Any]] = []
    while true {
      let service = IOIteratorNext(iterator)
      guard service != 0 else { break }
      defer { IOObjectRelease(service) }
      var properties: [String: Any] = [:]
      for key in ["BatteryInstalled", "DesignCapacity", "AppleRawMaxCapacity", "CycleCount"] {
        if let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() { properties[key] = value }
      }
      if properties["BatteryInstalled"] as? Bool == true { packs.append(properties) }
    }
    return interpret(sources: descriptions, smart: packs.count == 1 ? packs.first : nil)
  }
}

enum DeviceThermal: Equatable {
  case nominal, fair, serious, critical, unknown
  init(_ state: ProcessInfo.ThermalState) {
    switch state {
    case .nominal: self = .nominal
    case .fair: self = .fair
    case .serious: self = .serious
    case .critical: self = .critical
    @unknown default: self = .unknown
    }
  }
  var title: String {
    switch self {
    case .nominal: return tr("正常", "Nominal")
    case .fair: return tr("略有热压力", "Fair")
    case .serious: return tr("较高热压力", "Serious")
    case .critical: return tr("极高热压力", "Critical")
    case .unknown: return tr("未知", "Unknown")
    }
  }
  var attention: Bool { self == .serious || self == .critical }
}

struct SleepAssertion: Identifiable, Equatable {
  let pid: Int
  let owner: String
  let kind: String
  let reason: String
  let assertionID: String
  var id: String { "\(pid)/\(assertionID)" }
  var blocksSleep: Bool {
    ["PreventSystemSleep", "PreventUserIdleSystemSleep", "NoIdleSleepAssertion", "PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"].contains(kind)
  }
  var effect: String {
    switch kind {
    case "PreventSystemSleep": return tr("阻止系统睡眠", "Prevents system sleep")
    case "PreventUserIdleSystemSleep", "NoIdleSleepAssertion": return tr("阻止空闲时自动睡眠", "Prevents idle system sleep")
    case "PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion": return tr("保持显示器唤醒", "Prevents idle display sleep")
    case "UserIsActive": return tr("系统记录用户活动", "System reports user activity")
    default: return tr("其他电源管理声明", "Other power assertion")
    }
  }
}
struct SleepReport: Equatable {
  let readable: Bool
  let summary: [String: Int]
  let assertions: [SleepAssertion]
  let skippedOwnerLines: Int
  let kernelReported: Bool
  static let unknown = SleepReport(readable: false, summary: [:], assertions: [], skippedOwnerLines: 0, kernelReported: false)
  var activeSleepStatus: Bool? {
    guard readable else { return nil }
    let keys = ["PreventSystemSleep", "PreventUserIdleSystemSleep", "PreventUserIdleDisplaySleep"]
    if (keys + ["NoIdleSleepAssertion", "NoDisplaySleepAssertion"]).contains(where: { (summary[$0] ?? 0) > 0 }) || assertions.contains(where: \.blocksSleep) { return true }
    guard keys.allSatisfy({ summary[$0] != nil }), skippedOwnerLines == 0, !kernelReported else { return nil }
    return false
  }
  static func parse(_ text: String) -> SleepReport {
    var summary = [String: Int](), assertions = [SleepAssertion]()
    var inSummary = false, inOwners = false, sawSummary = false, sawOwners = false, skipped = 0, kernel = false
    let pattern = try? NSRegularExpression(pattern: #"^\s*pid\s+(\d+)\((.*)\):\s+\[([^\]]+)\]\s+\S+\s+(\S+)\s+named:\s+"(.*)"\s*$"#)
    for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if line == "Assertion status system-wide:" { sawSummary = true; inSummary = true; continue }
      if line == "Listed by owning process:" { sawOwners = true; inOwners = true; inSummary = false; continue }
      if line.hasPrefix("Kernel Assertions:") {
        inOwners = false
        kernel = !(line == "Kernel Assertions: 0x0" || line == "Kernel Assertions: 0" || line.lowercased() == "kernel assertions: none")
        continue
      }
      if inSummary {
        let parts = line.split(whereSeparator: \.isWhitespace)
        if parts.count == 2, let count = Int(parts[1]), count >= 0 { summary[String(parts[0])] = count }
      }
      if inOwners && line.hasPrefix("pid ") {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        if let match = pattern?.firstMatch(in: line, range: range), match.numberOfRanges == 6 {
          func field(_ i: Int) -> String { Range(match.range(at: i), in: line).map { String(line[$0]) } ?? "" }
          if let pid = Int(field(1)), pid > 0 {
            assertions.append(SleepAssertion(pid: pid, owner: field(2), kind: field(4), reason: field(5), assertionID: field(3)))
          } else { skipped += 1 }
        } else { skipped += 1 }
      }
    }
    guard sawSummary, sawOwners, !summary.isEmpty else { return .unknown }
    // Some processes own several distinct assertions. Preserve their individual reasons.
    var seen = Set<String>()
    return SleepReport(readable: true, summary: summary, assertions: assertions.filter { seen.insert($0.id).inserted },
      skippedOwnerLines: skipped, kernelReported: kernel)
  }
  static func read() -> SleepReport {
    guard let result = LocalCommand.run("/usr/bin/pmset", ["-g", "assertions"], timeout: 3, outputLimit: 256_000),
      result.status == 0 else { return .unknown }
    let data = result.data
    return parse(String(decoding: data, as: UTF8.self))
  }
}

struct DeviceCPUActivity: Identifiable, Equatable {
  let id: String
  let name: String
  let percent: Double
  static func top(_ rows: [TaskRow], threads: Int) -> [DeviceCPUActivity] {
    guard threads > 0 else { return [] }
    return rows.compactMap { row -> DeviceCPUActivity? in
      guard let cpu = row.cpu, cpu.isFinite, cpu >= 0,
        cpu <= 100 * Double(threads) + 0.1 else { return nil }
      return DeviceCPUActivity(id: row.id, name: row.name, percent: min(100, cpu / Double(threads)))
    }.sorted { $0.percent == $1.percent ? $0.id < $1.id : $0.percent > $1.percent }.prefix(8).map { $0 }
  }
}

struct DeviceHealthSnapshot {
  let battery: DeviceBattery
  let thermal: DeviceThermal
  let sleep: SleepReport
  let checked: Date
  static func read() -> DeviceHealthSnapshot {
    DeviceHealthSnapshot(battery: DeviceBattery.read(), thermal: DeviceThermal(ProcessInfo.processInfo.thermalState),
      sleep: SleepReport.read(), checked: Date())
  }
  static var fixture: DeviceHealthSnapshot {
    DeviceHealthSnapshot(battery: DeviceBattery(presence: .present, chargePercent: 76, capacityHealthPercent: 91,
      charging: false, onAC: true, health: "Good", condition: nil, cycles: 148), thermal: .fair,
      sleep: SleepReport(readable: true, summary: ["PreventSystemSleep": 0, "PreventUserIdleSystemSleep": 1, "PreventUserIdleDisplaySleep": 0],
        assertions: [
          SleepAssertion(pid: 101, owner: tr("示例播放器", "Sample Player"), kind: "PreventUserIdleSystemSleep", reason: tr("正在播放媒体", "Media playback"), assertionID: "fixture-1"),
          SleepAssertion(pid: 102, owner: tr("示例系统服务", "Sample System Service"), kind: "UserIsActive", reason: tr("用户活动", "User activity"), assertionID: "fixture-2")
        ], skippedOwnerLines: 0, kernelReported: false), checked: Date())
  }
}

@MainActor final class DeviceHealthReader: ObservableObject {
  @Published private(set) var snapshot: DeviceHealthSnapshot?
  @Published private(set) var loading = false
  let fixture: Bool
  init(fixture: Bool = false) {
    self.fixture = fixture
    if fixture { snapshot = .fixture }
  }
  func refresh() {
    guard !loading, !fixture else { return }
    loading = true
    Task.detached(priority: .utility) { [weak self] in
      let result = DeviceHealthSnapshot.read()
      await MainActor.run { [weak self] in
        self?.snapshot = result; self?.loading = false
      }
    }
  }
}
