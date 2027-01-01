import Foundation
import Darwin
import SystemConfiguration
import Combine

struct NetworkAddress: Equatable, Hashable {
  let value: String
  let family: Int32
  var linkLocal: Bool { family == AF_INET ? value.hasPrefix("169.254.") : value.lowercased().hasPrefix("fe80:") }
  var usable: Bool { !linkLocal && value != "0.0.0.0" && value != "::" && value != "::1" }
}
struct NetworkCounter: Equatable {
  let rx, tx: UInt64
}
struct NetworkRate: Equatable {
  let rx, tx: Double
  static func between(_ old: NetworkCounter?, _ new: NetworkCounter?, seconds: Double) -> NetworkRate? {
    guard let old, let new, seconds > 0, seconds <= 8, seconds.isFinite, new.rx >= old.rx, new.tx >= old.tx else { return nil }
    return NetworkRate(rx: Double(new.rx - old.rx) / seconds / 1_000_000, tx: Double(new.tx - old.tx) / seconds / 1_000_000)
  }
  var active: Bool { rx > 0 || tx > 0 }
}
enum NetworkKind: Equatable { case physical, tunnel, virtual }
enum NetworkMedium: Equatable { case ethernet, wifi, firewire }
struct NetworkInterface: Identifiable, Equatable {
  let name: String
  let index: UInt32
  let kind: NetworkKind
  let label: String
  let medium: NetworkMedium?
  let addresses: [NetworkAddress]
  let enabled: Bool
  let running: Bool
  let linkActive: Bool?
  let counter: NetworkCounter?
  let linkBits: UInt64?
  var id: String { "\(name)-\(index)" }
  var configured: Bool { addresses.contains { $0.usable } }
  var carriesPhysicalTraffic: Bool { kind == .physical && enabled && running && linkActive != false }
  func visible(recentTraffic: Bool) -> Bool { kind == .physical || (enabled && (configured || recentTraffic)) }
}
struct NetworkPoint: Equatable {
  let time: TimeInterval
  let rate: NetworkRate?
}
struct NetworkRow: Identifiable {
  let interface: NetworkInterface
  let points: [NetworkPoint]
  var id: String { interface.id }
  var rate: NetworkRate? { points.last?.rate }
}
struct NetworkFrame {
  var rows: [NetworkRow] = []
  var aggregate: [NetworkPoint] = []
  var sampledAt: TimeInterval = 0
  var available = false
}
/// NET_RT_IFLIST2 returns 64-bit octet counters; getifaddrs supplies addresses/flags.
/// Kernel indices, rather than address rows, identify each interface exactly once.
enum NetworkProbe {
  struct LinkData {
    let counter: NetworkCounter
    let speed: UInt64?
  }
  static func links() -> [UInt32: LinkData]? {
    var mib = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
    for _ in 0..<2 {
      var size = 0
      guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0, size < 16_000_000 else { return nil }
      var bytes = [UInt8](repeating: 0, count: size)
      guard sysctl(&mib, UInt32(mib.count), &bytes, &size, nil, 0) == 0 else { continue }
      return bytes.withUnsafeBytes { raw -> [UInt32: LinkData]? in
        var result: [UInt32: LinkData] = [:]
        var offset = 0
        while offset + 4 <= size {
          let len = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
          guard len >= 4, offset + len <= size else { return nil }
          if raw[offset + 3] == UInt8(RTM_IFINFO2), len >= MemoryLayout<if_msghdr2>.size {
            let h = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
            let d = h.ifm_data
            result[UInt32(h.ifm_index)] = LinkData(counter: NetworkCounter(rx: d.ifi_ibytes, tx: d.ifi_obytes), speed: d.ifi_baudrate > 0 ? d.ifi_baudrate : nil)
          }
          offset += len
        }
        return result
      }
    }
    return nil
  }
  static func physicalInterfaces() -> [String: (String, NetworkMedium)] {
    let interfaces = SCNetworkInterfaceCopyAll() as NSArray
    var result: [String: (String, NetworkMedium)] = [:]
    for entry in interfaces {
      let interface = entry as! SCNetworkInterface
      guard let bsd = SCNetworkInterfaceGetBSDName(interface) as String?, let type = SCNetworkInterfaceGetInterfaceType(interface) else { continue }
      if type == kSCNetworkInterfaceTypeEthernet || type == kSCNetworkInterfaceTypeIEEE80211 || type == kSCNetworkInterfaceTypeFireWire {
        // Bridge, VLAN and tunnel interface types are intentionally not counted as physical.
        if bsd.hasPrefix("en") || bsd.hasPrefix("fw") {
          let medium: NetworkMedium = type == kSCNetworkInterfaceTypeIEEE80211 ? .wifi : (type == kSCNetworkInterfaceTypeFireWire ? .firewire : .ethernet)
          result[bsd] = (SCNetworkInterfaceGetLocalizedDisplayName(interface) as String? ?? bsd, medium)
        }
      }
    }
    return result
  }
  static func read() -> [NetworkInterface]? {
    var first: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&first) == 0, let first else { return nil }
    defer { freeifaddrs(first) }
    let data = links()
    let physical = physicalInterfaces()
    let store = SCDynamicStoreCreate(nil, "OhMyMac.Network" as CFString, nil, nil)
    var flags: [String: UInt32] = [:]
    var addresses: [String: Set<NetworkAddress>] = [:]
    var item: UnsafeMutablePointer<ifaddrs>? = first
    while let p = item {
      let i = p.pointee
      let name = String(cString: i.ifa_name)
      flags[name] = i.ifa_flags
      if let a = i.ifa_addr {
        let family = Int32(a.pointee.sa_family)
        if family == AF_INET || family == AF_INET6 {
          var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
          if getnameinfo(a, socklen_t(a.pointee.sa_len), &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
            addresses[name, default: []].insert(NetworkAddress(value: String(cString: buffer), family: family))
          }
        }
      }
      item = i.ifa_next
    }
    return flags.compactMap { name, f -> NetworkInterface? in
      guard f & UInt32(IFF_LOOPBACK) == 0 else { return nil }
      let index = if_nametoindex(name)
      guard index > 0 else { return nil }
      let isTunnel = name.hasPrefix("utun") || name.hasPrefix("tun") || name.hasPrefix("tap") || name.hasPrefix("ppp") || name.hasPrefix("ipsec")
      let kind: NetworkKind = physical[name] != nil ? .physical : (isTunnel ? .tunnel : .virtual)
      let sorted = (addresses[name] ?? []).sorted { ($0.family, $0.value) < ($1.family, $1.value) }
      let running = f & UInt32(IFF_RUNNING) != 0
      let state = store.flatMap { SCDynamicStoreCopyValue($0, "State:/Network/Interface/\(name)/Link" as CFString) } as? [String: Any]
      let linkActive = kind == .physical ? state?["Active"] as? Bool : nil
      return NetworkInterface(name: name, index: index, kind: kind, label: physical[name]?.0 ?? name, medium: physical[name]?.1, addresses: sorted, enabled: f & UInt32(IFF_UP) != 0, running: running, linkActive: linkActive, counter: data?[index]?.counter, linkBits: kind == .physical && running && linkActive != false ? data?[index]?.speed : nil)
    }.sorted { $0.name < $1.name }
  }
}
struct NetworkHistory {
  private(set) var previous: [String: NetworkInterface] = [:]
  private(set) var points: [String: [NetworkPoint]] = [:]
  private(set) var aggregate: [NetworkPoint] = []
  private(set) var last: TimeInterval?
  private var wasPresent = Set<String>()
  mutating func ingest(_ interfaces: [NetworkInterface]?, at now: TimeInterval) -> NetworkFrame {
    let oldIDs = Set(previous.values.filter { $0.carriesPhysicalTraffic }.map(\.id))
    let elapsed = last.map { now - $0 } ?? 0
    last = now
    let active = interfaces ?? []
    let ids = Set(active.map(\.id))
    let physicalIDs = Set(active.filter { $0.carriesPhysicalTraffic }.map(\.id))
    func trimmed(_ entries: [NetworkPoint]) -> [NetworkPoint] { Array(entries.filter { now - $0.time <= 60 }) }
    // A disappearing interface gets a gap, including if the same index/name later returns.
    for id in wasPresent.subtracting(ids) { points[id, default: []].append(NetworkPoint(time: now, rate: nil)) }
    wasPresent = ids
    var rows: [NetworkRow] = []
    var currentRates: [String: NetworkRate] = [:]
    for entry in active {
      let old = previous[entry.id]
      let continuous = entry.enabled && old?.enabled == true && old?.kind == entry.kind && old?.running == entry.running && old?.linkActive == entry.linkActive
      let rate = continuous ? NetworkRate.between(old?.counter, entry.counter, seconds: elapsed) : nil
      if let rate { currentRates[entry.id] = rate }
      points[entry.id, default: []].append(NetworkPoint(time: now, rate: rate))
      points[entry.id] = trimmed(points[entry.id] ?? [])
      let series = points[entry.id] ?? []
      if entry.visible(recentTraffic: series.contains { $0.rate?.active == true }) { rows.append(NetworkRow(interface: entry, points: series)) }
    }
    for id in Array(points.keys) where !ids.contains(id) {
      let kept = trimmed(points[id] ?? [])
      if kept.isEmpty { points.removeValue(forKey: id) } else { points[id] = kept }
    }
    let physicalRates = physicalIDs.compactMap { currentRates[$0] }
    // Strict physical scope: do not count the same packets again through utun, bridge, awdl, etc.
    let sum: NetworkRate? = !physicalIDs.isEmpty && physicalIDs == oldIDs && physicalRates.count == physicalIDs.count ? NetworkRate(rx: physicalRates.reduce(0) { $0 + $1.rx }, tx: physicalRates.reduce(0) { $0 + $1.tx }) : nil
    aggregate.append(NetworkPoint(time: now, rate: sum))
    aggregate = trimmed(aggregate)
    previous = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
    return NetworkFrame(rows: rows.sorted { a, b in
      func rank(_ item: NetworkRow) -> Int {
        let k = item.interface.kind
        if k == .physical { return item.interface.enabled && item.interface.configured ? 0 : 3 }
        return k == .tunnel ? 1 : 2
      }
      if rank(a) == rank(b) { return a.interface.name < b.interface.name }
      return rank(a) < rank(b)
    }, aggregate: aggregate, sampledAt: now, available: interfaces != nil)
  }
}

private final class EgressDelegate: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
@MainActor final class NetworkModel: ObservableObject {
  @Published private(set) var frame = NetworkFrame()
  @Published private(set) var publicIPv4: String?
  @Published private(set) var publicIPv6: String?
  @Published private(set) var publicChecked = false
  @Published private(set) var publicCheckedAt: Date?
  @Published private(set) var publicLoading = false
  private var timer: Task<Void, Never>?
  private var sampler = NetworkHistory()
  private var previousWall: Date?
  private var publicTask: Task<Void, Never>?
  func start() {
    guard timer == nil else { return }
    timer = Task { [weak self] in
      while !Task.isCancelled {
        let data = await Task.detached(priority: .utility) { NetworkProbe.read() }.value
        guard !Task.isCancelled, let self else { break }
        let wall = Date()
        let now = ProcessInfo.processInfo.systemUptime
        if let previous = self.previousWall {
          let gap = wall.timeIntervalSince(previous)
          if gap <= 0 || gap > 8 { _ = self.sampler.ingest(nil, at: now) }
        }
        self.previousWall = wall
        self.frame = self.sampler.ingest(data, at: now)
        try? await Task.sleep(nanoseconds: 2_000_000_000)
      }
    }
  }
  func stop() {
    timer?.cancel(); timer = nil
    publicTask?.cancel(); publicTask = nil; publicLoading = false
    frame = NetworkFrame(); sampler = NetworkHistory(); previousWall = nil
  }
  static func validIP(_ raw: String, family: Int32) -> String? {
    let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard value.count <= 45 && !value.isEmpty else { return nil }
    var storage = in6_addr()
    return value.withCString { inet_pton(family, $0, &storage) == 1 } ? value : nil
  }
  private nonisolated static func query(_ address: String, family: Int32, session: URLSession) async -> String? {
    guard let url = URL(string: address) else { return nil }
    do {
      let (bytes, reply) = try await session.data(from: url)
      guard (reply as? HTTPURLResponse)?.statusCode == 200, bytes.count <= 64, let text = String(data: bytes, encoding: .utf8) else { return nil }
      return await validIP(text, family: family)
    } catch { return nil }
  }
  /// The only code path contacting the public IP provider. Invoked by the explicit UI button.
  func refreshPublic() {
    guard !publicLoading else { return }
    publicLoading = true
    publicIPv4 = nil; publicIPv6 = nil
    publicTask = Task { [weak self] in
      let config = URLSessionConfiguration.ephemeral
      config.httpCookieStorage = nil; config.urlCache = nil; config.httpShouldSetCookies = false
      config.timeoutIntervalForRequest = 6; config.timeoutIntervalForResource = 8
      let session = URLSession(configuration: config, delegate: EgressDelegate(), delegateQueue: nil)
      defer { session.invalidateAndCancel() }
      async let v4 = Self.query("https://api.ipify.org", family: AF_INET, session: session)
      async let v6 = Self.query("https://api6.ipify.org", family: AF_INET6, session: session)
      let values = await (v4, v6)
      guard !Task.isCancelled, let self else { return }
      self.publicIPv4 = values.0; self.publicIPv6 = values.1; self.publicChecked = true; self.publicCheckedAt = Date(); self.publicLoading = false
    }
  }
}
