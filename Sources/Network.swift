import Foundation
import Darwin
import SystemConfiguration
import Combine
import Network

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
  private var timer: Task<Void, Never>?
  private var sampler = NetworkHistory()
  private var previousWall: Date?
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
    frame = NetworkFrame(); sampler = NetworkHistory(); previousWall = nil
  }
}

enum EgressGroup: String, CaseIterable {
  case domestic, international
}
enum EgressEndpoint: String, Identifiable, CaseIterable {
  case ipCN, ipip, cloudflare, ipinfo
  var id: String { rawValue }
  var group: EgressGroup {
    switch self {
    case .ipCN, .ipip: return .domestic
    case .cloudflare, .ipinfo: return .international
    }
  }
  var label: String {
    switch self {
    case .ipCN: return "IP.cn"
    case .ipip: return "IPIP.net"
    case .cloudflare: return "Cloudflare"
    case .ipinfo: return "IPinfo"
    }
  }
  var source: String {
    switch self {
    case .ipCN: return "https://my.ip.cn/"
    case .ipip: return "https://myip.ipip.net/"
    case .cloudflare: return "https://www.cloudflare.com/cdn-cgi/trace"
    case .ipinfo: return "https://ipinfo.io/ip"
    }
  }
}

enum EgressStatus: String, Equatable {
  case waiting, checking, success, failure, offline
}
struct EgressObservation: Equatable {
  let address: String
  let family: Int32
  let checkedAt: Date
}
struct EgressResult: Identifiable, Equatable {
  let endpoint: EgressEndpoint
  var status: EgressStatus = .waiting
  var lastSuccess: EgressObservation?
  var lastAttempt: Date?
  var id: EgressEndpoint { endpoint }
  mutating func finish(address: EgressParsedAddress?, at date: Date) {
    lastAttempt = date
    if let address {
      lastSuccess = EgressObservation(address: address.value, family: address.family, checkedAt: date)
      status = .success
    } else { status = .failure }
  }
}
struct EgressParsedAddress: Equatable {
  let value: String
  let family: Int32
}
enum EgressParser {
  static let maximumBytes = 4096

  static func address(_ input: String) -> EgressParsedAddress? {
    let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, value.utf8.count <= 45, !value.contains("\0") else { return nil }
    var v4 = in_addr()
    if value.withCString({ inet_pton(AF_INET, $0, &v4) }) == 1 {
      let b = withUnsafeBytes(of: &v4) { Array($0) }
      guard b.count == 4, b[0] != 0, b[0] != 10, b[0] != 127, b[0] < 224,
        !(b[0] == 100 && (64...127).contains(b[1])),
        !(b[0] == 169 && b[1] == 254), !(b[0] == 172 && (16...31).contains(b[1])),
        !(b[0] == 192 && b[1] == 168) else { return nil }
      return EgressParsedAddress(value: value, family: AF_INET)
    }
    var v6 = in6_addr()
    if value.withCString({ inet_pton(AF_INET6, $0, &v6) }) == 1 {
      let b = withUnsafeBytes(of: &v6) { Array($0) }
      // Reject nonpublic, scoped and IPv4-mapped IPv6 values; don't turn an
      // internal proxy/redirect error message into a purported public IP.
      guard b.count == 16, b[0] & 0xe0 == 0x20 else { return nil } // global-unicast 2000::/3
      return EgressParsedAddress(value: value, family: AF_INET6)
    }
    return nil
  }

  static func parse(_ data: Data, endpoint: EgressEndpoint) -> EgressParsedAddress? {
    guard !data.isEmpty, data.count <= maximumBytes, let body = String(data: data, encoding: .utf8) else { return nil }
    switch endpoint {
    case .ipCN, .ipip:
      // Their current HTTPS responses start with "ip：" / "当前 IP：" and
      // then a numeric address followed by whitespace and optional location text.
      // Only parse that specific leading field, never arbitrary IP-like substrings.
      let pattern = endpoint == .ipCN ? #"(?i)^ip[：:]\s*([^\s]+)(?:\s|$)"# : #"^当前\s*IP[：:]\s*([^\s]+)(?:\s|$)"#
      let clean = body.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let regex = try? NSRegularExpression(pattern: pattern),
        let match = regex.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)),
        let token = Range(match.range(at: 1), in: clean) else { return nil }
      return address(String(clean[token]))
    case .cloudflare:
      let lines = body.split(whereSeparator: \.isNewline)
      let hits = lines.filter { $0.hasPrefix("ip=") }
      guard hits.count == 1, let hit = hits.first else { return nil }
      return address(String(hit.dropFirst(3)))
    case .ipinfo:
      return address(body)
    }
  }
}

struct EgressGeneration {
  private(set) var token = UUID()
  mutating func invalidate() { token = UUID() }
  func accepts(_ expected: UUID, active: Bool, cancelled: Bool) -> Bool {
    active && !cancelled && token == expected
  }
}
enum EgressSchedule {
  static let normalInterval: TimeInterval = 15 * 60
  static let debounce: TimeInterval = 2
  static func retryDelay(failureCount: Int) -> TimeInterval {
    guard failureCount > 0 else { return normalInterval }
    return min(normalInterval, 60 * pow(2, Double(min(4, failureCount - 1))))
  }
}

enum EgressLoader {
  static func session() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.httpShouldSetCookies = false
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.timeoutIntervalForRequest = 6
    config.timeoutIntervalForResource = 9
    config.httpMaximumConnectionsPerHost = 1
    // Do not override connectionProxyDictionary: preserve the user's normal
    // proxy/policy routing. HTTPS, system certificate checks and no redirects.
    return URLSession(configuration: config, delegate: EgressDelegate(), delegateQueue: nil)
  }

  static func load(_ endpoint: EgressEndpoint, session: URLSession) async -> EgressParsedAddress? {
    guard let url = URL(string: endpoint.source) else { return nil }
    do {
      var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
      request.setValue("text/plain", forHTTPHeaderField: "Accept")
      let (stream, response) = try await session.bytes(for: request)
      defer { stream.task.cancel() }
      guard (response as? HTTPURLResponse)?.statusCode == 200,
        response.expectedContentLength < 0 || response.expectedContentLength <= EgressParser.maximumBytes else { return nil }
      var data = Data()
      for try await byte in stream {
        guard !Task.isCancelled, data.count < EgressParser.maximumBytes else { return nil }
        data.append(byte)
      }
      return EgressParser.parse(data, endpoint: endpoint)
    } catch { return nil }
  }
}

/// App-lifetime egress probes. No dependency on the tab's visibility or local
/// sampling. Network change invalidates in-flight results; successful endpoints
/// wait 15 minutes, failed endpoints retry separately with capped backoff.
@MainActor final class EgressModel: ObservableObject {
  @Published private(set) var results = EgressEndpoint.allCases.map { EgressResult(endpoint: $0) }
  let fixture: Bool
  private var monitor: NWPathMonitor?
  private var active = false
  private var reachable: Bool?
  private var observerToken = UUID()
  private var generation = EgressGeneration()
  private var waitTask: Task<Void, Never>?
  private var batchTask: Task<Void, Never>?
  private var due: [EgressEndpoint: Date] = [:]
  private var failures: [EgressEndpoint: Int] = [:]
  var loading: Bool { results.contains { $0.status == .checking } }

  init(fixture: Bool = false) {
    self.fixture = fixture
    if fixture { fillFixture() }
  }

  private func fillFixture() {
    let now = Date()
    for i in results.indices {
      let address = results[i].endpoint.group == .domestic ? "192.0.2.42" : "198.51.100.42"
      if results[i].endpoint == .ipinfo {
        results[i].lastSuccess = EgressObservation(address: "2001:db8::42", family: AF_INET6, checkedAt: now.addingTimeInterval(-1200))
        results[i].finish(address: nil, at: now)
      } else {
        results[i].finish(address: EgressParsedAddress(value: address, family: AF_INET), at: now)
      }
    }
  }

  func start() {
    guard !active else { return }
    active = true
    if fixture { return }
    let pathMonitor = NWPathMonitor()
    monitor = pathMonitor
    let token = UUID()
    observerToken = token
    pathMonitor.pathUpdateHandler = { [weak self] path in
      let reachable = path.status == .satisfied
      Task { @MainActor [weak self] in
        guard let self, self.active, self.observerToken == token else { return }
        self.pathChanged(reachable: reachable)
      }
    }
    pathMonitor.start(queue: DispatchQueue(label: "OhMyMac.EgressPath", qos: .utility))
  }

  func stop() {
    active = false
    observerToken = UUID()
    reachable = nil
    monitor?.cancel(); monitor = nil
    invalidateBatch()
    due.removeAll(); failures.removeAll()
    if !fixture { for i in results.indices { results[i].status = .waiting } }
  }

  private func invalidateBatch() {
    generation.invalidate()
    waitTask?.cancel(); waitTask = nil
    batchTask?.cancel(); batchTask = nil
  }

  private func pathChanged(reachable: Bool) {
    self.reachable = reachable
    invalidateBatch()
    failures.removeAll()
    let now = Date()
    for i in results.indices {
      results[i].status = reachable ? .waiting : .offline
      due[results[i].endpoint] = now
    }
    if reachable { schedule(after: EgressSchedule.debounce) }
  }

  func refresh() {
    if fixture { fillFixture(); return }
    guard active, reachable == true else { return }
    invalidateBatch()
    let now = Date()
    for i in results.indices {
      due[results[i].endpoint] = now
      results[i].status = .waiting
    }
    launchDue()
  }

  private func schedule(after delay: TimeInterval) {
    guard active, reachable == true, !fixture else { return }
    waitTask?.cancel()
    let token = generation.token
    waitTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: UInt64(max(0, min(EgressSchedule.normalInterval, delay)) * 1_000_000_000))
      guard let self, self.generation.accepts(token, active: self.active, cancelled: Task.isCancelled) else { return }
      self.waitTask = nil
      self.launchDue()
    }
  }

  private func launchDue() {
    guard active, reachable == true, batchTask == nil, !fixture else { return }
    let now = Date()
    let endpoints = EgressEndpoint.allCases.filter { (due[$0] ?? .distantPast) <= now }
    guard !endpoints.isEmpty else {
      schedule(after: max(0.25, (due.values.min() ?? now.addingTimeInterval(EgressSchedule.normalInterval)).timeIntervalSince(now)))
      return
    }
    for i in results.indices where endpoints.contains(results[i].endpoint) { results[i].status = .checking }
    let token = generation.token
    batchTask = Task { [weak self] in
      let session = EgressLoader.session()
      defer { session.invalidateAndCancel() }
      await withTaskGroup(of: (EgressEndpoint, EgressParsedAddress?).self) { group in
        for endpoint in endpoints {
          group.addTask { (endpoint, await EgressLoader.load(endpoint, session: session)) }
        }
        for await (endpoint, address) in group {
          guard let self, self.generation.accepts(token, active: self.active, cancelled: Task.isCancelled) else { group.cancelAll(); break }
          self.apply(endpoint: endpoint, address: address, at: Date())
        }
      }
      guard let self, self.generation.accepts(token, active: self.active, cancelled: Task.isCancelled) else { return }
      self.batchTask = nil
      let next = self.due.values.min() ?? Date().addingTimeInterval(EgressSchedule.normalInterval)
      self.schedule(after: max(0.25, next.timeIntervalSinceNow))
    }
  }

  private func apply(endpoint: EgressEndpoint, address: EgressParsedAddress?, at date: Date) {
    guard let index = results.firstIndex(where: { $0.endpoint == endpoint }) else { return }
    results[index].finish(address: address, at: date)
    let count = address != nil ? 0 : min(5, (failures[endpoint] ?? 0) + 1)
    failures[endpoint] = count
    due[endpoint] = date.addingTimeInterval(EgressSchedule.retryDelay(failureCount: count))
  }
}
