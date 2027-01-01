import SwiftUI

private let diskTint = ThemeColors.disk
private let readTint = mint
private let writeTint = ThemeColors.blue
func rateLabel(_ value: Double?) -> String {
  guard let value, value.isFinite, value >= 0 else { return "— MB/s" }
  if value > 0 && value < 0.05 { return "<0.1 MB/s" }
  return String(format: "%.1f MB/s", value)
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
          Capsule().fill(ThemeColors.overlay.opacity(0.10)).overlay(alignment: .leading) {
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
          Capsule().fill(ThemeColors.overlay.opacity(0.10)).overlay(alignment: .leading) {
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
// Disk rates share the resource cards' dashed grid, equal window, inset,
// typography and line treatment, but retain their own measured MB/s scale.
private struct DiskLiveTrend: View {
  let points: [DiskPoint]
  var readingPeak: Double? {
    points.compactMap { point -> Double? in
      guard let rate = point.rate, rate.read.isFinite, rate.write.isFinite,
        rate.read >= 0, rate.write >= 0 else { return nil }
      return max(rate.read, rate.write)
    }.max()
  }
  var body: some View {
    let peak = readingPeak
    let scale = max(1, peak ?? 0)
    let end = points.last?.date ?? Date()
    VStack(spacing: 4) {
      HStack(spacing: 4) {
        Text(tr("实时 · 60 秒", "Live · 60 s")).font(.system(size: 12, weight: .medium))
        Spacer(minLength: 2)
        Text(tr("峰值", "Peak")).font(.caption).foregroundColor(muted)
        Text(rateLabel(peak)).code(11).foregroundColor(diskTint)
      }.lineLimit(1).minimumScaleFactor(0.68)
      HStack(spacing: 2) {
        VStack(alignment: .trailing, spacing: 0) {
          Text(axis(scale)); Spacer(); Text(axis(scale / 2)); Spacer(); Text("0")
        }.code(9).foregroundColor(muted).lineLimit(1).minimumScaleFactor(0.7).frame(width: 23)
        Canvas { ctx, size in
          let layout = MetricPlotGeometry(size)
          layout.grid(ctx)
          for (key, tint) in [(\DiskRate.read, readTint), (\DiskRate.write, writeTint)] {
            var stroke = Path()
            var dots = Path()
            var previous: Date?
            var latest: CGPoint?
            for point in points {
              guard let rate = point.rate,
                (0...60).contains(end.timeIntervalSince(point.date)),
                rate[keyPath: key].isFinite, rate[keyPath: key] >= 0
              else { previous = nil; continue }
              let value = rate[keyPath: key]
              let p = layout.point(x: 1 - end.timeIntervalSince(point.date) / 60, y: value / scale)
              if let before = previous, (0...12.5).contains(point.date.timeIntervalSince(before)) {
                stroke.addLine(to: p)
              } else {
                stroke.move(to: p)
                dots.addEllipse(in: CGRect(x: p.x - 1.7, y: p.y - 1.7, width: 3.4, height: 3.4))
              }
              previous = point.date
              if point.date == end { latest = p }
            }
            ctx.stroke(stroke, with: .color(tint.opacity(0.1)), style: StrokeStyle(lineWidth: 4, lineJoin: .round))
            ctx.stroke(stroke, with: .color(tint), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
            ctx.fill(dots, with: .color(tint))
            if let latest {
              for r: CGFloat in [5.5, 3, 1.4] {
                ctx.fill(Path(ellipseIn: CGRect(x: latest.x - r, y: latest.y - r, width: 2 * r, height: 2 * r)),
                  with: .color(r > 4 ? tint.opacity(0.24) : r == 3 ? tint : ThemeColors.pointCenter))
              }
            }
          }
        }.overlay {
          if peak == nil { Text(tr("暂无有效采样", "No readings")).font(.caption).foregroundColor(muted) }
        }.clipped()
      }.frame(minHeight: 39, maxHeight: 74)
    }.help(tr("过去 60 秒磁盘读写速度，单位 MB/s（绿色读取，蓝色写入）；缺测不连线。", "Disk read/write throughput over the last 60 seconds, in MB/s (green read, blue write); gaps are not connected."))
  }
  private func axis(_ value: Double) -> String {
    value >= 10 ? String(format: "%.0f", value) : String(format: "%.1f", value)
  }
}
private struct DiskCurrentRates: View {
  let rate: DiskRate?
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 4) {
        Text(tr("磁盘读写", "Disk read/write")).font(.system(size: 12, weight: .medium))
        Spacer(minLength: 2)
        Text("MB/s").font(.caption2).foregroundColor(muted)
      }
      HStack(spacing: 5) {
        Label(tr("读取", "Read"), systemImage: "arrow.down").font(.caption).foregroundColor(readTint)
        Spacer(minLength: 2)
        Text(rateLabel(rate?.read)).code(11).foregroundColor(rate == nil ? muted : readTint)
      }.lineLimit(1).minimumScaleFactor(0.78)
      HStack(spacing: 5) {
        Label(tr("写入", "Write"), systemImage: "arrow.up").font(.caption).foregroundColor(writeTint)
        Spacer(minLength: 2)
        Text(rateLabel(rate?.write)).code(11).foregroundColor(rate == nil ? muted : writeTint)
      }.lineLimit(1).minimumScaleFactor(0.78)
    }
  }
}
struct DiskTrend: View {
  let points: [DiskPoint]
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      DiskCurrentRates(rate: points.last?.rate)
      DiskLiveTrend(points: points)
    }
  }
}
struct DiskMetric: View {
  @ObservedObject var model: Monitor
  @Binding var tab: Int
  var height: CGFloat = 328
  @State private var choice = DiskFrame.totalID
  var body: some View {
    let disk = model.frame.disk
    let device = disk.devices.first { $0.id == choice }
    let id = device?.id ?? DiskFrame.totalID
    let volume = device != nil ? device?.usage : disk.usage
    let points = disk.points[id] ?? []
    let percent = volume?.percentUsed
    let usageText = volume.flatMap { value in
      value.used.map { Hardware.storage($0) + " / " + Hardware.storage(value.capacity) }
    } ?? "—"
    VStack(alignment: .leading, spacing: MetricCardLayout.spacing(height)) {
      MetricHeader(title: tr("磁盘", "Disk"), value: percent, unavailable: tr("不可用", "Unavailable"), tint: diskTint,
        symbol: "internaldrive", height: height)
        .overlay(alignment: .topTrailing) {
          Button { tab = 2 } label: {
            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .medium)).foregroundColor(muted)
          }.buttonStyle(.plain).help(tr("查看各磁盘", "View all disks")).accessibilityLabel(tr("查看各磁盘", "View all disks"))
        }
      Text(tr("已用  ", "Used  ") + usageText)
        .font(.system(size: 12, weight: .medium)).foregroundColor(muted).lineLimit(1).minimumScaleFactor(0.75)
      DiskLiveTrend(points: points).frame(height: MetricCardLayout.trendHeight(height))
      Divider()
      VStack(alignment: .leading, spacing: MetricCardLayout.compact(height) ? 5 : 7) {
        DiskCurrentRates(rate: points.last?.rate)
        HStack(spacing: 4) {
          Text(tr("可用", "Free")).font(.caption).foregroundColor(muted)
          Spacer(minLength: 2)
          Text(volume.flatMap { $0.used != nil ? Hardware.storage($0.available) : nil } ?? "—").code(12).foregroundColor(volume?.used == nil ? muted : diskTint)
        }.lineLimit(1).minimumScaleFactor(0.75)
        Picker(tr("统计范围", "Scope"), selection: $choice) {
          Text(tr("本地总计", "Local total")).tag(DiskFrame.totalID)
          ForEach(disk.devices) { d in Text(d.id + " · " + d.name).tag(d.id) }
        }.labelsHidden().controlSize(.small).help(tr("本机物理磁盘，不含网络盘", "Local physical drives, excludes network"))
        Text(tr("本机磁盘 · 不含网络盘", "Local drives · excludes network"))
          .font(.caption2).foregroundColor(muted).lineLimit(1).minimumScaleFactor(0.75)
      }
    }.metricCard(tint: diskTint, height: height)
      .onChange(of: disk.devices.map(\.id)) { ids in
        if choice != DiskFrame.totalID && !ids.contains(choice) { choice = DiskFrame.totalID }
      }
  }
}
struct DiskOverview: View {
  let disk: DiskFrame
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label(tr("本地磁盘容量", "Local disk capacity"), systemImage: "internaldrive").font(.headline).foregroundColor(diskTint)
        Spacer()
        Text(tr("共享空间只统计一次", "Shared space counted only once"))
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
              Text(tr("无法读取网络盘的实际读写速度", "Network drive speed unavailable")).foregroundColor(muted).font(.caption)
            }.padding(12).frame(width: 220, height: 282, alignment: .topLeading).card()
          }
        }
      }.frame(height: 300)
      Text(tr("统计本地物理设备（MB = 100 万字节）；容量池不等于硬件标称容量，虚拟磁盘镜像不重复计数。", "Physical device traffic (MB = 1 million bytes); pool capacity differs from rated capacity; virtual disk images are not counted twice.")).font(.caption2).foregroundColor(muted)
    }.padding(12).card()
  }
}
