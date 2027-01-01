import Foundation
import Darwin

func networkRegression() {
  func sample(_ name: String, _ index: UInt32, _ kind: NetworkKind, _ rx: UInt64, _ tx: UInt64, addressed: Bool = true) -> NetworkInterface {
    NetworkInterface(name: name, index: index, kind: kind, label: name, medium: kind == .physical ? .ethernet : nil,
      addresses: addressed ? [NetworkAddress(value: "192.0.2.10", family: AF_INET)] : [], enabled: true, running: true, linkActive: kind == .physical ? true : nil,
      counter: NetworkCounter(rx: rx, tx: tx), linkBits: kind == .physical ? 1_000_000_000 : nil)
  }
  var h = NetworkHistory()
  let first = h.ingest([sample("en0", 1, .physical, 10, 20), sample("utun0", 2, .tunnel, 10, 20), sample("awdl0", 3, .virtual, 0, 0, addressed: false)], at: 10)
  precondition(first.aggregate.last?.rate == nil && first.rows.count == 2)
  let second = h.ingest([sample("en0", 1, .physical, 2_000_010, 4_000_020), sample("utun0", 2, .tunnel, 2_000_010, 4_000_020), sample("awdl0", 3, .virtual, 10, 10, addressed: false)], at: 12)
  precondition(second.aggregate.last?.rate == NetworkRate(rx: 1, tx: 2))
  precondition(second.rows.count == 3)
  let reset = h.ingest([sample("en0", 1, .physical, 1, 2)], at: 14)
  precondition(reset.aggregate.last?.rate == nil)
  let interrupted = h.ingest(nil, at: 16)
  precondition(!interrupted.available && interrupted.aggregate.last?.rate == nil)
  let reappeared = h.ingest([sample("en0", 1, .physical, 9, 10)], at: 18)
  precondition(reappeared.rows[0].rate == nil)
  precondition(NetworkRate.between(NetworkCounter(rx: 1, tx: 2), NetworkCounter(rx: 4, tx: 5), seconds: 9) == nil)
  // Egress fixtures are documentation examples, and never contact a server.
  func parse(_ text: String, _ endpoint: EgressEndpoint) -> EgressParsedAddress? {
    EgressParser.parse(Data(text.utf8), endpoint: endpoint)
  }
  precondition(parse("ip：192.0.2.19 示例", .ipCN)?.value == "192.0.2.19")
  precondition(parse("当前 IP：192.0.2.20 来自于：示例", .ipip)?.value == "192.0.2.20")
  precondition(parse("fl=0\nip=2001:db8::2\nloc=XX\n", .cloudflare)?.family == AF_INET6)
  precondition(parse("198.51.100.2\n", .ipinfo)?.family == AF_INET)
  precondition(parse("<html>IP=192.0.2.1</html>", .ipCN) == nil)
  precondition(parse("server error 192.0.2.1", .ipinfo) == nil)
  precondition(parse("ip=192.0.2.1\nip=198.51.100.1", .cloudflare) == nil)
  precondition(parse("ip：127.0.0.1", .ipCN) == nil)
  for bad in ["0.0.0.0", "10.0.0.1", "192.168.1.1", "169.254.3.2", "172.16.1.1", "100.64.1.2", "::1", "fe80::1", "fd00::1", "::ffff:1.1.1.1", "198.51.100.1:443"] {
    precondition(EgressParser.address(bad) == nil)
  }
  precondition(EgressParser.parse(Data(repeating: 32, count: 4097), endpoint: .ipinfo) == nil)
  precondition(EgressEndpoint.allCases.filter { $0.group == .domestic }.count == 2)
  precondition(EgressEndpoint.allCases.filter { $0.group == .international }.count == 2)
  let date = Date()
  var result = EgressResult(endpoint: .ipCN)
  result.finish(address: parse("ip：192.0.2.19 X", .ipCN), at: date)
  precondition(result.status == .success && result.lastSuccess?.checkedAt == date)
  let failed = date.addingTimeInterval(60)
  result.finish(address: nil, at: failed)
  precondition(result.status == .failure && result.lastAttempt == failed && result.lastSuccess?.checkedAt == date)
  // Distinct providers retain separate observed addresses and families; a later
  // timeout or offline path must not manufacture a successful result.
  var sameTarget = EgressResult(endpoint: .ipip)
  sameTarget.finish(address: parse("当前 IP：198.51.100.20 示例", .ipip), at: date)
  var overseas = EgressResult(endpoint: .cloudflare)
  overseas.finish(address: parse("ip=2001:db8::2", .cloudflare), at: date)
  precondition(sameTarget.lastSuccess?.address != result.lastSuccess?.address)
  precondition(sameTarget.lastSuccess?.family == result.lastSuccess?.family)
  precondition(overseas.lastSuccess?.family == AF_INET6 && overseas.lastSuccess?.address == "2001:db8::2")
  overseas.status = .offline
  precondition(overseas.status != .success && overseas.lastSuccess?.checkedAt == date)
  var noAnswer = EgressResult(endpoint: .ipinfo)
  noAnswer.finish(address: nil, at: failed)
  precondition(noAnswer.status == .failure && noAnswer.lastSuccess == nil && noAnswer.lastAttempt == failed)
  precondition(EgressSchedule.retryDelay(failureCount: 0) == 900)
  precondition(EgressSchedule.retryDelay(failureCount: 1) == 60)
  precondition(EgressSchedule.retryDelay(failureCount: 2) == 120)
  precondition(EgressSchedule.retryDelay(failureCount: 12) == 900)
  var generation = EgressGeneration()
  let firstRequest = generation.token
  precondition(generation.accepts(firstRequest, active: true, cancelled: false))
  generation.invalidate() // Path change, manual refresh or stop supersedes in-flight work.
  let latest = generation.token
  precondition(!generation.accepts(firstRequest, active: true, cancelled: false))
  precondition(!generation.accepts(latest, active: false, cancelled: false))
  precondition(!generation.accepts(latest, active: true, cancelled: true))
  precondition(generation.accepts(latest, active: true, cancelled: false))
  print("Egress regression: four source format parsers, invalid/private address rejection, duplicate fields, maximum bytes, independent last success/failure retry backoff and stale/cancelled generation gates passed")
  let actual = NetworkProbe.read()
  precondition(actual != nil && actual?.isEmpty == false)
  precondition(actual?.allSatisfy { !$0.name.hasPrefix("lo") } == true)
  print("Network regression: synthetic rates/gaps/reset/physical dedup/activity and local read passed; \(actual?.count ?? 0) non-loopback interfaces, \(actual?.filter { $0.counter != nil }.count ?? 0) 64-bit counters")
}
