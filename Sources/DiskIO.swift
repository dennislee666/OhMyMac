import AppKit
import IOKit

struct DiskCounters: Equatable {
  let identity, read, write: UInt64
}
struct DiskRate: Equatable {
  let read, write: Double
  static func between(_ previous: DiskCounters, _ current: DiskCounters, elapsed: Double, limit: Double) -> DiskRate? {
    guard elapsed.isFinite, elapsed > 0, elapsed <= limit, previous.identity == current.identity,
      current.read >= previous.read, current.write >= previous.write else { return nil }
    return DiskRate(read: Double(current.read - previous.read) / elapsed / 1e6,
      write: Double(current.write - previous.write) / elapsed / 1e6)
  }
  static func sum(_ rates: [DiskRate?]) -> DiskRate? {
    guard !rates.isEmpty, rates.allSatisfy({ $0 != nil }) else { return nil }
    return rates.compactMap { $0 }.reduce(DiskRate(read: 0, write: 0)) {
      DiskRate(read: $0.read + $1.read, write: $0.write + $1.write)
    }
  }
}
struct DiskPoint {
  let date: Date
  let rate: DiskRate?
}
struct DiskDevice: Identifiable {
  let id, name: String
  let rawSize: UInt64?
  let external: Bool
  let usage: VolumeUsage?
}
struct DiskFrame {
  let devices: [DiskDevice]
  let network: [DiskDevice]
  let usage: VolumeUsage?
  let points: [String: [DiskPoint]]
  static let empty = DiskFrame(devices: [], network: [], usage: nil, points: [:])
  static let totalID = "total"
}

struct DiskTopology {
  let devices: [DiskDevice]
  let network: [DiskDevice]
  let aggregate: VolumeUsage?
  static func usage(_ values: [(UInt64, UInt64)]) -> VolumeUsage? {
    guard !values.isEmpty, values.allSatisfy({ $0.0 > 0 && $0.1 <= $0.0 }) else { return nil }
    var total: UInt64 = 0, available: UInt64 = 0
    for (t, a) in values {
      let (newTotal, overflow) = total.addingReportingOverflow(t)
      let (newAvailable, overflow2) = available.addingReportingOverflow(a)
      guard !overflow && !overflow2 else { return nil }
      total = newTotal; available = newAvailable
    }
    return VolumeUsage(capacity: total, available: available, format: "Capacity pools")
  }
  static func read() -> DiskTopology {
    let list = Hardware.properties("/usr/sbin/diskutil", ["list", "-plist", "physical"])
    let apfs = Hardware.properties("/usr/sbin/diskutil", ["apfs", "list", "-plist"])
    let disks = list["AllDisksAndPartitions"] as? [[String: Any]] ?? []
    let containers = apfs["Containers"] as? [[String: Any]]
    var owner = [String: String]()
    var partsByDisk = [String: [[String: Any]]]()
    for d in disks {
      guard let id = d["DeviceIdentifier"] as? String else { continue }
      let parts = (d["Partitions"] as? [[String: Any]] ?? []) + [d]
      partsByDisk[id] = parts
      for part in parts {
        if let p = part["DeviceIdentifier"] as? String { owner[p] = id }
      }
    }
    var pools = [(UInt64, UInt64)]()
    var perDevice = [String: [(UInt64, UInt64)]]()
    var accounted = Set<String>()
    var unknown = Set<String>()
    var unmeasurable = false
    for c in containers ?? [] {
      let stores = (c["PhysicalStores"] as? [[String: Any]] ?? []).compactMap { $0["DeviceIdentifier"] as? String }
      let owners = Set(stores.compactMap { owner[$0] })
      guard !owners.isEmpty else { continue } // disk image, not a physical disk
      accounted.formUnion(stores)
      guard stores.allSatisfy({ owner[$0] != nil }),
        let total = (c["CapacityCeiling"] as? NSNumber)?.uint64Value,
        let free = (c["CapacityFree"] as? NSNumber)?.uint64Value, total > 0, free <= total else {
        unknown.formUnion(owners); unmeasurable = true; continue
      }
      pools.append((total, free))
      if owners.count == 1, let owner = owners.first { perDevice[owner, default: []].append((total, free)) }
      else { unknown.formUnion(owners) } // shared multi-drive pool cannot be apportioned per disk
    }
    var devices = [DiskDevice]()
    for d in disks {
      guard let id = d["DeviceIdentifier"] as? String else { continue }
      let info = Hardware.properties("/usr/sbin/diskutil", ["info", "-plist", id])
      for part in partsByDisk[id] ?? [] {
        guard let p = part["DeviceIdentifier"] as? String, !accounted.contains(p) else { continue }
        let content = part["Content"] as? String ?? ""
        if p == id && (partsByDisk[id]?.count ?? 0) > 1 { continue }
        if ["EFI", "Apple_Boot", "GUID_partition_scheme", "FDisk_partition_scheme"].contains(content) { continue }
        if content.contains("APFS") {
          unknown.insert(id); unmeasurable = true; continue
        }
        let props = Hardware.properties("/usr/sbin/diskutil", ["info", "-plist", p])
        guard let mount = props["MountPoint"] as? String, !mount.isEmpty else {
          unknown.insert(id); unmeasurable = true; continue
        }
        let v = VolumeUsage.read(URL(fileURLWithPath: mount))
        if v.used != nil { pools.append((v.capacity, v.available)); perDevice[id, default: []].append((v.capacity, v.available)) }
        else { unknown.insert(id); unmeasurable = true }
      }
      devices.append(DiskDevice(id: id, name: info["MediaName"] as? String ?? id,
        rawSize: (info["TotalSize"] as? NSNumber)?.uint64Value ?? (d["Size"] as? NSNumber)?.uint64Value,
        external: info["Internal"] as? Bool == false,
        usage: unknown.contains(id) ? nil : Self.usage(perDevice[id] ?? [])))
    }
    // If any pool could not be measured, don't label a partial total as all disks' capacity.
    let missingPools = containers == nil || unmeasurable || devices.contains { $0.usage == nil && !unknown.contains($0.id) }
    let validAggregate = !missingPools && !devices.isEmpty && !pools.isEmpty
    // MNT_NOWAIT uses the kernel's cached mount statistics; no round trip to a remote NAS.
    var mounts: UnsafeMutablePointer<statfs>?
    let mountCount = getmntinfo(&mounts, MNT_NOWAIT)
    var network = [DiskDevice]()
    if let mounts, mountCount > 0 {
      for i in 0..<Int(mountCount) {
        var m = mounts[i]
        func str<T>(_ tuple: inout T) -> String {
          withUnsafeBytes(of: &tuple) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        let format = str(&m.f_fstypename)
        guard m.f_flags & UInt32(MNT_LOCAL) == 0,
          ["smbfs", "nfs", "afpfs", "webdav"].contains(format) else { continue }
        let path = str(&m.f_mntonname)
        let (total, bad) = m.f_blocks.multipliedReportingOverflow(by: UInt64(m.f_bsize))
        let (available, bad2) = m.f_bavail.multipliedReportingOverflow(by: UInt64(m.f_bsize))
        let usage = !bad && !bad2 && total > 0 && available <= total
          ? VolumeUsage(capacity: total, available: available, format: format) : nil
        network.append(DiskDevice(id: path, name: URL(fileURLWithPath: path).lastPathComponent,
          rawSize: nil, external: true, usage: usage))
      }
    }
    return DiskTopology(devices: devices, network: network, aggregate: validAggregate ? Self.usage(pools) : nil)
  }
}

struct DiskIOReader {
  private var topology: DiskTopology?
  private var topologyTime = -Double.infinity
  private var previous = [String: DiskCounters]()
  private var previousTime: Double?
  private var history = [String: [DiskPoint]]()
  static func counters(disks: Set<String>) -> [String: DiskCounters] {
    guard !disks.isEmpty else { return [:] }
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"),
      &iterator) == KERN_SUCCESS else { return [:] }
    defer { IOObjectRelease(iterator) }
    var result = [String: DiskCounters]()
    var ambiguous = Set<String>()
    while true {
      let service = IOIteratorNext(iterator)
      if service == 0 { break }
      defer { IOObjectRelease(service) }
      func prop(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
      }
      guard let stats = prop(service, "Statistics") as? [String: Any],
        let read = (stats["Bytes (Read)"] as? NSNumber)?.uint64Value,
        let write = (stats["Bytes (Write)"] as? NSNumber)?.uint64Value else { continue }
      var identity: UInt64 = 0
      guard IORegistryEntryGetRegistryEntryID(service, &identity) == KERN_SUCCESS else { continue }
      var children: io_iterator_t = 0
      guard IORegistryEntryCreateIterator(service, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
        &children) == KERN_SUCCESS else { continue }
      var found = Set<String>()
      while true {
        let child = IOIteratorNext(children)
        if child == 0 { break }
        if let name = prop(child, "BSD Name") as? String, disks.contains(name),
          prop(child, "Whole") as? Bool == true { found.insert(name) }
        IOObjectRelease(child)
      }
      IOObjectRelease(children)
      guard found.count == 1, let name = found.first else { continue }
      if result[name] != nil { ambiguous.insert(name) }
      result[name] = DiskCounters(identity: identity, read: read, write: write)
    }
    for name in ambiguous { result.removeValue(forKey: name) }
    return result
  }
  mutating func read(date: Date, limit: Double, reset: Bool = false) -> DiskFrame {
    let now = ProcessInfo.processInfo.systemUptime
    if topology == nil || now - topologyTime >= 30 {
      topology = DiskTopology.read()
      topologyTime = now
    }
    guard let topology else { return .empty }
    let ids = Set(topology.devices.map(\.id))
    let current = Self.counters(disks: ids)
    let sampled = ProcessInfo.processInfo.systemUptime
    let elapsed = reset ? 0 : (previousTime.map { sampled - $0 } ?? 0)
    if let prior = history[DiskFrame.totalID]?.last?.date, prior >= date { history = [:] }
    let totalID = DiskFrame.totalID
    history = history.filter { $0.key == totalID || ids.contains($0.key) }
    var values = [DiskRate?]()
    for id in ids {
      let rate = previous[id].flatMap { old in current[id].flatMap { DiskRate.between(old, $0, elapsed: elapsed, limit: limit) } }
      values.append(rate)
      if let old = previous[id], let new = current[id], old.identity != new.identity { history[id] = [] }
      history[id, default: []].append(DiskPoint(date: date, rate: rate))
    }
    let sameScope = Set(previous.keys) == ids
    if !sameScope { history[totalID] = [] }
    history[totalID, default: []].append(DiskPoint(date: date, rate: sameScope ? DiskRate.sum(values) : nil))
    for id in Array(history.keys) { history[id] = Array(history[id]!.filter { date.timeIntervalSince($0.date) <= 60 }.suffix(30)) }
    previous = current
    previousTime = sampled
    return DiskFrame(devices: topology.devices, network: topology.network, usage: topology.aggregate, points: history)
  }
}
