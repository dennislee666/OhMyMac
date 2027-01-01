import SwiftUI

private let diskTint = Color(red: 1, green: 0.72, blue: 0.39)
private let readTint = mint
private let writeTint = Color(red: 0.45, green: 0.73, blue: 1)
func rateLabel(_ value: Double?) -> String {
  value.map { String(format: "%.1f MB/s", $0) } ?? "— MB/s"
}
struct DiskCapacity: View {
  let volume: VolumeUsage?
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let volume, let ratio = volume.percentUsed, let used = volume.used {
        HStack {
          Text(percent(ratio)).code(21).foregroundColor(diskTint)
          Spacer()
          Text(Hardware.storage(volume.capacity)).code(11)
        }
        GeometryReader { area in
          Capsule().fill(.white.opacity(0.10)).overlay(alignment: .leading) {
            Capsule().fill(diskTint).frame(width: area.size.width * ratio / 100)
          }
        }.frame(height: 7)
        Text(tr("已用 ", "Used ") + Hardware.storage(used)).code(11)
        Text(tr("可用 ", "Free ") + Hardware.storage(volume.available)).code(11).foregroundColor(muted)
      } else {
        Text(tr("容量不可用", "Capacity unavailable")).foregroundColor(muted).font(.caption)
      }
    }.lineLimit(1).minimumScaleFactor(0.7)
  }
}
struct DiskWideCapacity: View {
  let volume: VolumeUsage?
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      if let v = volume, let ratio = v.percentUsed, let used = v.used {
        HStack {
          Text(percent(ratio)).code(20).foregroundColor(diskTint)
          Spacer()
          Text(tr("总容量 ", "Total ") + Hardware.storage(v.capacity)).code(13)
        }
        GeometryReader { area in
          Capsule().fill(.white.opacity(0.10)).overlay(alignment: .leading) {
            Capsule().fill(LinearGradient(colors: [diskTint.opacity(0.65), diskTint], startPoint: .leading,
              endPoint: .trailing)).frame(width: area.size.width * ratio / 100)
          }
        }.frame(height: 9)
        HStack {
          Text(tr("已用 ", "Used ") + Hardware.storage(used)).code(12)
          Spacer()
          Text(tr("可用 ", "Free ") + Hardware.storage(v.available)).code(12).foregroundColor(muted)
        }
      } else { Text(tr("容量不可用", "Capacity unavailable")).foregroundColor(muted).font(.caption) }
    }
  }
}
struct DiskTrend: View {
  let points: [DiskPoint]
  var body: some View {
    let latest = points.last?.rate
    let maxRate = max(1, points.compactMap(\.rate).map { max($0.read, $0.write) }.max() ?? 1)
    VStack(alignment: .leading, spacing: 6) {
      Text(tr("磁盘 I/O", "Disk I/O")).font(.headline)
      HStack {
        Text(tr("读 ", "R ") + rateLabel(latest?.read)).foregroundColor(readTint)
        Spacer(minLength: 2)
      }.code(11).lineLimit(1).minimumScaleFactor(0.75)
      Text(tr("写 ", "W ") + rateLabel(latest?.write)).foregroundColor(writeTint).code(11)
        .lineLimit(1).minimumScaleFactor(0.75)
      HStack {
        Text(String(format: "%.1f MB/s", maxRate)).code(9)
        Spacer()
        Text("60s").code(9)
      }.foregroundColor(muted)
      Canvas { ctx, area in
        let end = points.last?.date ?? Date()
        for i in 0...2 {
          var grid = Path()
          let y = area.height * CGFloat(i) / 2
          grid.move(to: CGPoint(x: 0, y: y))
          grid.addLine(to: CGPoint(x: area.width, y: y))
          ctx.stroke(grid, with: .color(.white.opacity(0.09)), lineWidth: 1)
        }
        for (key, tint) in [(\DiskRate.read, readTint), (\DiskRate.write, writeTint)] {
          var trace = Path()
          var connected = false
          for point in points {
            guard let rate = point.rate else { connected = false; continue }
            let x = area.width * CGFloat(1 - end.timeIntervalSince(point.date) / 60)
            let y = area.height * CGFloat(1 - rate[keyPath: key] / maxRate)
            let p = CGPoint(x: x, y: y)
            if connected { trace.addLine(to: p) } else { trace.move(to: p); connected = true }
            ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)), with: .color(tint))
          }
          ctx.stroke(trace, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
      }.frame(minHeight: 65, maxHeight: 125).clipped()
      if latest == nil { Text(tr("采样中 / 无可靠计数", "Sampling / no verified counters")).font(.caption2).foregroundColor(muted) }
    }
  }
}
struct DiskMetric: View {
  @ObservedObject var model: Monitor
  @Binding var tab: Int
  @State private var choice = DiskFrame.totalID
  var body: some View {
    let disk = model.frame.disk
    let device = disk.devices.first { $0.id == choice }
    let id = device?.id ?? DiskFrame.totalID
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 5) {
        Label(tr("磁盘", "Disk"), systemImage: "internaldrive").font(.headline).foregroundColor(diskTint)
        Spacer(minLength: 0)
        Button { tab = 2 } label: { Image(systemName: "arrow.up.right") }.buttonStyle(.plain)
          .help(tr("查看各磁盘", "View all disks"))
      }
      Picker(tr("统计范围", "Scope"), selection: $choice) {
        Text(tr("本地总计", "Local total")).tag(DiskFrame.totalID)
        ForEach(disk.devices) { d in Text(d.id + " · " + d.name).tag(d.id) }
      }.labelsHidden().controlSize(.small)
      DiskCapacity(volume: device?.usage ?? (device == nil ? disk.usage : nil))
      Text(tr("独立容量池 · 不含网络盘", "Independent pools · excludes network"))
        .font(.caption2).foregroundColor(muted).lineLimit(1).minimumScaleFactor(0.75)
      Divider()
      DiskTrend(points: disk.points[id] ?? [])
      Spacer(minLength: 0)
    }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(diskTint.opacity(0.035), in: RoundedRectangle(cornerRadius: 16)).card()
  }
}
struct DiskOverview: View {
  let disk: DiskFrame
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label(tr("本地磁盘容量", "Local disk capacity"), systemImage: "internaldrive").font(.headline).foregroundColor(diskTint)
        Spacer()
        Text(tr("独立容量池；APFS 共享空间仅计一次", "Independent pools; shared APFS space counted once"))
          .font(.caption).foregroundColor(muted)
      }
      DiskWideCapacity(volume: disk.usage)
      ScrollView(.horizontal, showsIndicators: true) {
        HStack(alignment: .top, spacing: 10) {
          ForEach(disk.devices) { device in
            VStack(alignment: .leading, spacing: 7) {
              Text(device.name).font(.headline).lineLimit(1)
              Text(device.id + " · " + (device.external ? tr("外置", "External") : tr("内置", "Internal"))
                + (device.rawSize.map { " · " + Hardware.storage($0) } ?? ""))
                .foregroundColor(muted).font(.caption).lineLimit(1)
              DiskCapacity(volume: device.usage)
              Divider()
              DiskTrend(points: disk.points[device.id] ?? []).frame(height: 142)
            }.padding(12).frame(width: 220, height: 282, alignment: .topLeading).card()
          }
          ForEach(disk.network) { device in
            VStack(alignment: .leading, spacing: 7) {
              Label(device.name, systemImage: "network").font(.headline).lineLimit(1)
              Text(tr("网络卷 · 不计入本地总量", "Network volume · excluded from local total")).foregroundColor(muted).font(.caption)
              DiskCapacity(volume: device.usage)
              Text(tr("远端物理 I/O 不可验证", "Remote physical I/O unavailable")).foregroundColor(muted).font(.caption)
            }.padding(12).frame(width: 220, height: 282, alignment: .topLeading).card()
          }
        }
      }.frame(height: 300)
      Text(tr("统计本地物理设备（MB = 100 万字节）；容量池不等于硬件标称容量，虚拟磁盘镜像不重复计数。", "Physical device traffic (MB = 1 million bytes); pool capacity differs from rated capacity; virtual disk images are not counted twice.")).font(.caption2).foregroundColor(muted)
    }.padding(12).card()
  }
}
