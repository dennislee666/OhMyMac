import SwiftUI
import Combine

private let netRX = mint
private let netTX = ThemeColors.blue
private func netSpeed(_ value: Double?) -> String {
  value.map { $0 < 0.001 && $0 > 0 ? "<0.001 MB/s" : String(format: "%.3f MB/s", $0) } ?? "— MB/s"
}
private func linkSpeed(_ value: UInt64?) -> String {
  guard let value else { return "—" }
  return value >= 1_000_000_000 ? String(format: "%.2f Gbps", Double(value) / 1e9) : String(format: "%.0f Mbps", Double(value) / 1e6)
}
private struct NetworkTrend: View {
  let points: [NetworkPoint]
  let now: TimeInterval
  var peak: Double { max(0.001, points.compactMap(\.rate).map { max($0.rx, $0.tx) }.max() ?? 0) }
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(tr("近 60 秒", "Last 60 s")); Spacer(); Text(String(format: "%.3f MB/s", peak)).monospacedDigit()
      }.font(.system(size: 10)).foregroundColor(muted)
      GeometryReader { proxy in
        let w = proxy.size.width, h = proxy.size.height
        ZStack {
          Path { path in
            for fraction in [0.0, 0.5, 1.0] {
              path.move(to: CGPoint(x: 0, y: h * fraction)); path.addLine(to: CGPoint(x: w, y: h * fraction))
            }
          }.stroke(ThemeColors.overlay.opacity(0.10), lineWidth: 1)
          ForEach([true, false], id: \.self) { rx in
            Path { path in
              var last: TimeInterval?
              for sample in points {
                guard let rate = sample.rate else { last = nil; continue }
                let x = w * CGFloat(max(0, min(1, 1 - (now - sample.time) / 60)))
                let y = h * CGFloat(1 - min(1, (rx ? rate.rx : rate.tx) / peak))
                let p = CGPoint(x: x, y: y)
                if let l = last, sample.time - l <= 8 { path.addLine(to: p) } else { path.move(to: p) }
                last = sample.time
              }
            }.stroke(rx ? netRX : netTX, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
          }
          if !points.contains(where: { $0.rate != nil }) {
            Text(tr("等待有效采样", "Waiting for samples")).font(.system(size: 10)).foregroundColor(muted)
          }
        }.clipped()
      }.frame(height: 38)
      HStack { Text("−60s"); Spacer(); Text(tr("现在", "Now")) }.font(.system(size: 9)).foregroundColor(muted)
    }
  }
}
private struct NetworkRateLabels: View {
  let rate: NetworkRate?
  var body: some View {
    HStack(spacing: 12) {
      Label(tr("接收 ", "In ") + netSpeed(rate?.rx), systemImage: "arrow.down").code(12).foregroundColor(netRX)
      Label(tr("发送 ", "Out ") + netSpeed(rate?.tx), systemImage: "arrow.up").code(12).foregroundColor(netTX)
    }.lineLimit(1).minimumScaleFactor(0.8)
  }
}
private struct NetworkIPList: View {
  let addresses: [NetworkAddress]
  let tunnel: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      ForEach([AF_INET, AF_INET6], id: \.self) { family in
        let values = addresses.filter { $0.family == family }
        HStack(alignment: .top, spacing: 6) {
          Text(family == AF_INET ? "IPv4" : "IPv6").font(.system(size: 10, weight: .medium)).foregroundColor(muted).frame(width: 32, alignment: .leading)
          if values.isEmpty { Text("—").code(11).foregroundColor(muted) }
          else {
            VStack(alignment: .leading, spacing: 2) {
              ForEach(values, id: \.self) { address in
                Text(address.value + (address.linkLocal ? tr("（链路本地）", " (link-local)") : "")).code(11).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
              }
            }
          }
        }
      }
    }
  }
}
private struct NetworkInterfaceCard: View {
  let row: NetworkRow
  let now: TimeInterval
  var name: String {
    switch row.interface.kind {
    case .physical:
      switch row.interface.medium {
      case .wifi: return "Wi‑Fi"
      case .ethernet: return tr("有线以太网", "Ethernet")
      case .firewire: return "FireWire"
      case nil: return tr("物理网卡", "Physical interface")
      }
    case .tunnel: return tr("虚拟隧道（可能为 VPN）", "Virtual tunnel (may be VPN)")
    case .virtual: return tr("活动虚拟网卡", "Active virtual interface")
    }
  }
  var status: String {
    let i = row.interface
    if !i.enabled || !i.running || i.linkActive == false { return tr("未连接/未启用", "Down / disconnected") }
    if i.linkActive == true || i.configured || row.rate?.active == true { return tr("活动", "Active") }
    return tr("链路状态未知", "Link state unknown")
  }
  var isActive: Bool {
    let i = row.interface
    return i.enabled && i.running && i.linkActive != false && (i.linkActive == true || i.configured || row.rate?.active == true)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Image(systemName: row.interface.medium == .wifi ? "wifi" : (row.interface.kind == .physical ? "network" : "point.topleft.down.to.point.bottomright.curvepath"))
        Text(name).font(.system(size: 13, weight: .semibold)); Text(row.interface.name).code(12).foregroundColor(muted)
        Spacer()
        Circle().fill(isActive ? mint : muted).frame(width: 6, height: 6)
        Text(status).font(.system(size: 10)).foregroundColor(muted)
      }
      if row.interface.kind == .physical {
        Text(row.interface.label + " · " + tr("连接速率：", "Link speed: ") + linkSpeed(row.interface.linkBits)).font(.system(size: 11)).foregroundColor(muted)
      }
      NetworkIPList(addresses: row.interface.addresses, tunnel: row.interface.kind == .tunnel)
      NetworkRateLabels(rate: row.rate)
      NetworkTrend(points: row.points, now: now)
    }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
  }
}
struct NetworkView: View {
  var monitorVisible = true
  var visibilityChanges: AnyPublisher<Bool, Never>? = nil
  @StateObject private var model = NetworkModel()
  var frame: NetworkFrame { model.frame }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .top, spacing: 12) {
          VStack(alignment: .leading, spacing: 7) {
            Text(tr("本机网络速度", "Total network speed")).font(.system(size: 14, weight: .semibold)).foregroundColor(mint)
            NetworkRateLabels(rate: frame.aggregate.last?.rate)
            NetworkTrend(points: frame.aggregate, now: frame.sampledAt)
            Text(tr("总速度只统计本机实际网卡，VPN 等重复流量不另加。", "Counts actual network adapters without counting VPN or other virtual traffic twice.")).font(.system(size: 10)).foregroundColor(muted)
          }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
          VStack(alignment: .leading, spacing: 7) {
            HStack {
              Text(tr("公网 IP（对外地址）", "Public IP (external address)")).font(.system(size: 14, weight: .semibold)); Spacer()
              Button(model.publicLoading ? tr("查询中…", "Checking…") : tr("查询公网 IP", "Check public IP")) { model.refreshPublic() }.disabled(model.publicLoading)
            }
            HStack {
              Text("IPv4").foregroundColor(muted); Text(model.publicIPv4 ?? "—").textSelection(.enabled)
            }.code(12)
            HStack {
              Text("IPv6").foregroundColor(muted); Text(model.publicIPv6 ?? "—").textSelection(.enabled)
            }.code(12)
            if let checked = model.publicCheckedAt { Text(tr("查询时间 ", "Checked ") + checked.formatted(date: .omitted, time: .standard)).font(.caption2).foregroundColor(muted) }
            if model.publicChecked && model.publicIPv4 == nil && model.publicIPv6 == nil { Text(tr("无法获取出口地址。", "Egress lookup unavailable.")).font(.system(size: 11)).foregroundColor(muted) }
            Text(tr("仅点击时通过 HTTPS 请求 ipify.org；服务会看到请求来源 IP。结果是本次请求的出口地址，不代表所有应用均走相同 VPN。", "Manual HTTPS lookup via ipify.org only. The service sees the request source IP. Result is this request’s egress, not necessarily every app’s VPN exit.")).font(.system(size: 10)).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
          }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
        }
        if !frame.available {
          Text(tr("正在读取网卡，或系统统计暂不可用。", "Reading interfaces, or system counters are unavailable.")).font(.caption).foregroundColor(muted)
        }
        Text(tr("网络连接（有线、Wi-Fi 和正在使用的虚拟连接）", "Network connections (wired, Wi-Fi and active virtual)")).font(.system(size: 14, weight: .semibold))
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], alignment: .leading, spacing: 12) {
          ForEach(frame.rows) { row in NetworkInterfaceCard(row: row, now: frame.sampledAt) }
        }
        Text(tr("局域网与隧道地址来自系统；隧道不一定是 VPN。速率为十进制 MB/s（1 MB = 1,000,000 字节）；初次采样、断线、计数重置或不可读时显示空白。", "LAN and tunnel addresses are from the OS; a tunnel does not necessarily mean a VPN. Live rates use decimal MB/s. Initial, interrupted, reset or unavailable counters are blank.")).font(.system(size: 10)).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
      }.padding(.bottom, 8)
    }.onAppear { if monitorVisible { model.start() } }
      .onReceive(visibilityChanges ?? Empty<Bool, Never>().eraseToAnyPublisher()) { visible in
        if visible { model.start() } else { model.stop() }
      }.onDisappear { model.stop() }
  }
}
