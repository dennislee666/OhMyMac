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
  let actual = NetworkProbe.read()
  precondition(actual != nil && actual?.isEmpty == false)
  precondition(actual?.allSatisfy { !$0.name.hasPrefix("lo") } == true)
  print("Network regression: synthetic rates/gaps/reset/physical dedup/activity and local read passed; \(actual?.count ?? 0) non-loopback interfaces, \(actual?.filter { $0.counter != nil }.count ?? 0) 64-bit counters")
}
