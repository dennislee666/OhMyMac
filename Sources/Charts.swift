import SwiftUI

private struct QuietGPU: View {
  let value: Double?
  var body: some View {
    Text(verbatim: "--")
      .font(.system(size: 13, weight: .medium, design: .monospaced))
      .foregroundColor(muted.opacity(0.65))
      .accessibilityLabel(value == nil ? tr("GPU 无读数", "GPU data unavailable") : "GPU 0%")
  }
}

struct ProcessMeter: View {
  let row: TaskRow
  let index: Int
  let scale: Double
  let active: Bool
  var body: some View {
    HStack(spacing: 6) {
      if MachineCapacity.quietGPU(index, row.metric(index)) {
        QuietGPU(value: row.metric(index)).frame(width: 87, alignment: .trailing)
      } else if let value = row.metric(index) {
        Capsule().fill(ThemeColors.overlay.opacity(0.08)).frame(width: 55, height: 5)
          .overlay(alignment: .leading) {
            Capsule().fill(colors[index].opacity(active ? 1 : 0.74)).frame(
              width: 55 * value / scale)
          }
        Text(index == 2 ? size(row.ram) : percent(value)).code()
          .foregroundColor(active ? colors[index] : ThemeColors.label)
          .lineLimit(1).minimumScaleFactor(0.8).frame(width: 87, alignment: .trailing)
      } else {
        Text("—").foregroundColor(muted).help(tr("没有有效的进程计数", "No valid process counter"))
      }
    }.frame(width: 148, alignment: .trailing)
  }
}

// Shared geometry/header for all four Monitor resource cards.
enum MetricCardLayout {
  static func compact(_ height: CGFloat) -> Bool { height < 345 }
  static func spacing(_ height: CGFloat) -> CGFloat { compact(height) ? 8 : 10 }
  static func padding(_ height: CGFloat) -> CGFloat { compact(height) ? 12 : 14 }
  static func trendHeight(_ height: CGFloat) -> CGFloat { min(93, max(58, height - 290)) }
}

private struct Dial: View {
  let value: Double?
  let tint: Color
  let symbol: String
  let compact: Bool
  var body: some View {
    let value = validLoad(value)
    ZStack {
      Circle().stroke(ThemeColors.overlay.opacity(0.085), lineWidth: 6)
      if let value, value > 0 {
        Circle().trim(from: 0, to: value / 100)
          .stroke(
            AngularGradient(colors: [tint.opacity(0.55), tint, tint], center: .center),
            style: StrokeStyle(lineWidth: 6, lineCap: .round)
          )
          .rotationEffect(.degrees(-90)).shadow(color: tint.opacity(0.26), radius: 4)
      }
      Image(systemName: symbol).font(.system(size: compact ? 20 : 22, weight: .medium)).foregroundColor(
        value == nil ? muted : tint)
    }.frame(width: compact ? 52 : 56, height: compact ? 52 : 56).padding(4).accessibilityHidden(true)
  }
}
struct MetricHeader: View {
  let title: String
  let value: Double?
  let unavailable: String
  let tint: Color
  let symbol: String
  let height: CGFloat
  var body: some View {
    let compact = MetricCardLayout.compact(height)
    let value = validLoad(value)
    HStack(spacing: compact ? 8 : 10) {
      Dial(value: value, tint: tint, symbol: symbol, compact: compact)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.headline).foregroundColor(tint).lineLimit(1).minimumScaleFactor(0.7)
        Text(value == nil ? unavailable : percent(value))
          .font(.system(size: value == nil ? (compact ? 21 : 23) : (compact ? 30 : 34), weight: .semibold, design: .rounded))
          .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
      }
      Spacer(minLength: 0)
    }
  }
}
extension View {
  func metricCard(tint: Color, height: CGFloat) -> some View {
    self.padding(MetricCardLayout.padding(height))
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(LinearGradient(colors: [tint.opacity(0.085), .clear],
        startPoint: .topLeading, endPoint: .center), in: RoundedRectangle(cornerRadius: 16))
      .card()
  }
}
struct MetricPlotGeometry {
  let w, h: CGFloat
  init(_ size: CGSize) { w = max(1, size.width - 10); h = max(1, size.height - 12) }
  func point(x: Double, y: Double) -> CGPoint {
    CGPoint(x: 5 + w * CGFloat(min(1, max(0, x))), y: 6 + h * CGFloat(1 - min(1, max(0, y))))
  }
  func grid(_ ctx: GraphicsContext) {
    var grid = Path()
    for i in 0...4 {
      let y = 6 + h * CGFloat(i) / 4
      grid.move(to: CGPoint(x: 5, y: y)); grid.addLine(to: CGPoint(x: 5 + w, y: y))
      let x = 5 + w * CGFloat(i) / 4
      grid.move(to: CGPoint(x: x, y: 6)); grid.addLine(to: CGPoint(x: x, y: h + 6))
    }
    ctx.stroke(grid, with: .color(ThemeColors.overlay.opacity(0.13)), style: StrokeStyle(lineWidth: 0.65, dash: [2, 3]))
  }
}

private struct Plot: View, Equatable {
  let series: Series
  static func == (a: Plot, b: Plot) -> Bool {
    a.series.now == b.series.now && a.series.duration == b.series.duration
      && a.series.index == b.series.index
  }
  var body: some View {
    Canvas { ctx, s in
      let color = colors[series.index]
      let layout = MetricPlotGeometry(s)
      let h = layout.h
      func position(_ v: Series.Vertex) -> CGPoint {
        layout.point(x: series.fraction(v.date), y: v.value / 100)
      }
      layout.grid(ctx)
      var stroke = Path()
      var area = Path()
      var dots = Path()
      for segment in series.segments {
        guard let start = segment.first, let end = segment.last else { continue }
        let a = position(start)
        let b = position(end)
        if segment.count == 1 {
          dots.addEllipse(in: CGRect(x: a.x - 1.7, y: a.y - 1.7, width: 3.4, height: 3.4))
          continue
        }
        stroke.move(to: a)
        area.move(to: a)
        for point in segment.dropFirst() {
          let p = position(point)
          stroke.addLine(to: p)
          area.addLine(to: p)
        }
        area.addLine(to: CGPoint(x: b.x, y: h + 6))
        area.addLine(to: CGPoint(x: a.x, y: h + 6))
        area.closeSubpath()
      }
      let peakY = h * (1 - (series.peak ?? 0) / 100)
      ctx.fill(
        area,
        with: .linearGradient(
          Gradient(colors: [color.opacity(0.32), color.opacity(0.02)]),
          startPoint: CGPoint(x: 0, y: peakY), endPoint: CGPoint(x: 0, y: h + 6)))
      ctx.stroke(
        stroke, with: .color(color.opacity(0.10)),
        style: StrokeStyle(lineWidth: 4, lineJoin: .round))
      ctx.stroke(
        stroke, with: .color(color),
        style: StrokeStyle(
          lineWidth: series.duration == 60 ? 1.9 : 1.3, lineCap: .round, lineJoin: .round))
      ctx.fill(dots, with: .color(color))
      if let end = series.segments.last?.last, end.date == series.now {
        let p = position(end)
        for r: CGFloat in [5.5, 3, 1.4] {
          ctx.fill(
            Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
            with: .color(r > 4 ? color.opacity(0.24) : r == 3 ? color : ThemeColors.pointCenter))
        }
      }
    }
  }
}

private struct Trend: View {
  let series: Series
  @State private var hover: Double?
  private static let format: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    return f
  }()
  func label(_ date: Date) -> String { String(Self.format.string(from: date).prefix(5)) }
  var body: some View {
    let tint = colors[series.index]
    let long = series.duration > 60
    let hit = hover.flatMap { series.nearest($0) }
    let value = hit?.values[series.index]
    VStack(spacing: 4) {
      HStack(spacing: 4) {
        Text(long ? tr("最近 10 小时", "Last 10 hours") : tr("实时 · 60 秒", "Live · 60 s")).font(
          .system(size: 12, weight: .medium))
        Spacer()
        if let hover {
          let time = hit?.date ?? series.now.addingTimeInterval((hover - 1) * series.duration)
          Text(Self.format.string(from: time)).code(11).foregroundColor(muted)
          Text(value == nil ? tr("缺测", "No data") : percent(value)).code(11).foregroundColor(tint)
        } else {
          Text(tr("峰值", "Peak")).font(.caption).foregroundColor(muted)
          Text(percent(series.peak)).code(11).foregroundColor(tint)
        }
      }
      HStack(spacing: 2) {
        VStack(alignment: .trailing, spacing: 0) {
          Text("100")
          Spacer()
          Text("50")
          Spacer()
          Text("0")
        }.code(9).foregroundColor(muted).frame(width: 20)
        Plot(series: series).equatable()
          .overlay {
            if series.peak == nil {
              Text(tr("暂无有效采样", "No readings")).font(.caption).foregroundColor(muted)
            } else if long, let first = series.segments.first?.first,
              series.fraction(first.date) > 0.77
            {
              Text(tr("正在积累历史数据", "Building history")).font(.caption).foregroundColor(muted)
            }
          }
          .overlay {
            GeometryReader { proxy in
              let w = max(1, proxy.size.width - 10)
              Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                switch phase {
                case .active(let p): hover = min(1, max(0, (p.x - 5) / w))
                case .ended: hover = nil
                }
              }
              if let hover {
                let x = 5 + w * (hit.map { series.fraction($0.date) } ?? hover)
                Rectangle().fill(tint.opacity(0.6)).frame(width: 1).offset(x: x).allowsHitTesting(
                  false)
                if let value {
                  Circle().fill(tint).overlay(Circle().stroke(ThemeColors.pointCenter, lineWidth: 1))
                    .frame(width: 7, height: 7)
                    .position(x: x, y: 6 + (proxy.size.height - 12) * (1 - value / 100))
                    .allowsHitTesting(false)
                }
              }
            }
          }
      }.frame(minHeight: long ? 55 : 39, maxHeight: long ? 118 : 74)
      if long {
        HStack {
          Text(label(series.now.addingTimeInterval(-36000)))
          Spacer()
          Text(label(series.now.addingTimeInterval(-18000)))
          Spacer()
          Text(label(series.now))
        }.code(10).foregroundColor(muted).padding(.leading, 24)
      }
    }.accessibilityElement(children: .combine)
  }
}

private struct SwapMeter: View {
  let usage: SwapUsage?
  private var hint: String {
    guard let usage else { return tr("无法读取交换区用量", "Swap usage is unavailable") }
    guard usage.total > 0 else { return tr("系统尚未分配交换区", "No swap space allocated yet") }
    return tr(
      "已用交换区 / 当前已分配空间。macOS 会按需调整容量。",
      "Swap used / currently allocated space. macOS adjusts capacity as needed.")
  }

  var body: some View {
    let tint = colors[2]
    VStack(spacing: 4) {
      HStack(spacing: 5) {
        Image(systemName: "arrow.left.arrow.right").foregroundColor(tint).accessibilityHidden(true)
        Text(tr("交换区已用", "Swap used")).font(.system(size: 12, weight: .medium))
        Spacer(minLength: 2)
        if let usage {
          Text(usage.used == 0 ? "0 MB" : size(usage.used)).code(12).foregroundColor(tint)
          if usage.total > 0 {
            Text("/ " + size(usage.total)).code(11).foregroundColor(muted)
          } else {
            Text(tr("未分配", "Unallocated")).font(.caption).foregroundColor(muted)
          }
        } else {
          Text(tr("暂无读数", "Unavailable")).font(.caption).foregroundColor(muted)
        }
      }.lineLimit(1).minimumScaleFactor(0.8)
      HStack(spacing: 8) {
        Capsule().fill(ThemeColors.overlay.opacity(0.085))
          .overlay(alignment: .leading) {
            if let load = usage?.percentage, load > 0 {
              GeometryReader { geo in
                Capsule().fill(
                  LinearGradient(colors: [tint.opacity(0.55), tint], startPoint: .leading, endPoint: .trailing)
                ).frame(width: geo.size.width * load / 100)
              }
            }
          }.frame(height: 6)
        Text(percent(usage?.percentage)).code(11).foregroundColor(usage?.percentage == nil ? muted : tint)
      }
    }.help(hint).accessibilityElement(children: .combine).accessibilityHint(hint)
  }
}

private struct CoreBars: View {
  let cpu: Bool
  let frame: Frame
  var compact = false
  @State private var hover: Int?
  @State private var plotWidth: CGFloat = 0
  private var perCore: Bool { cpu || frame.gpu.cores.contains { $0 != nil } }
  private var values: [Double?] {
    if cpu { return frame.cpuCores }
    return perCore ? frame.gpu.cores : frame.gpu.stages
  }
  private func label(_ i: Int) -> String {
    if perCore { return String(i + 1) }
    return [tr("设备", "Device"), tr("渲染", "Renderer"), tr("分块", "Tiler")][i]
  }
  private func name(_ i: Int) -> String {
    guard perCore else { return label(i) }
    return cpu ? tr("逻辑核心 \(i+1)", "CPU \(i+1)") : tr("GPU 核心 \(i+1)", "GPU \(i+1)")
  }
  private func number(_ value: Double?) -> String {
    guard let value else { return "--" }
    if value > 0 && value < 1 { return "<1%" }
    return String(format: "%.0f%%", value)
  }

  var body: some View {
    let readings = values
    let tint = colors[cpu ? 0 : 1]
    VStack(spacing: 4) {
      HStack(spacing: 4) {
        Text(perCore ? tr("逐核占用", "Core load") : tr("GPU 分项负载", "GPU activity"))
          .font(.system(size: 12, weight: .medium))
        Spacer(minLength: 2)
        if let hover, readings.indices.contains(hover) {
          Text(name(hover) + " · " + percent(readings[hover])).foregroundColor(tint)
        } else {
          if perCore && plotWidth > 0 && CGFloat(readings.count) * 25 > plotWidth {
            Label(tr("横向滚动", "Scroll"), systemImage: "arrow.left.and.right").foregroundColor(muted)
          } else {
            Text(perCore ? "0 – 100%" : tr("未提供逐核读数", "No per-core data")).foregroundColor(muted)
          }
        }
      }.font(.caption).lineLimit(1).minimumScaleFactor(0.8)
      GeometryReader { proxy in
        if readings.isEmpty || (!perCore && readings.allSatisfy({ $0 == nil })) {
          Text(tr("暂无有效采样", "No readings")).font(.caption).foregroundColor(muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          let visibleCount = min(readings.count, max(1, Int(proxy.size.width / 25)))
          let width = proxy.size.width / CGFloat(visibleCount)
          ScrollView(.horizontal, showsIndicators: visibleCount < readings.count) {
            LazyHStack(spacing: 0) {
              ForEach(readings.indices, id: \.self) { i in
                let value = readings[i]
                let focus = hover == i
                VStack(spacing: 5) {
                  Text(number(value)).code(perCore ? 10 : 11).foregroundColor(
                    value == nil ? muted : tint
                  )
                  .lineLimit(1).minimumScaleFactor(0.7)
                  GeometryReader { gauge in
                    let filled = gauge.size.height * CGFloat((value ?? 0) / 100)
                    let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
                    ZStack(alignment: .bottom) {
                      shape.fill(tint.opacity(focus ? 0.17 : 0.07))
                      if filled > 0 {
                        LinearGradient(
                          colors: [tint, tint.opacity(0.44)], startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: filled)
                        .overlay(alignment: .top) {
                          Rectangle().fill(tint).frame(height: min(1.5, filled))
                        }.clipShape(RoundedRectangle(cornerRadius: min(4, filled / 2)))
                      }
                    }.clipShape(shape)
                  }.frame(width: min(perCore ? 28 : 48, width * 0.6))
                  Text(label(i)).code(10).foregroundColor(focus ? ThemeColors.label : muted)
                }.frame(width: width, height: proxy.size.height)
                  .contentShape(Rectangle())
                  .onHover { inside in
                    if inside { hover = i } else if hover == i { hover = nil }
                  }
                  .help(name(i) + " · " + percent(value))
                  .accessibilityElement(children: .ignore)
                  .accessibilityLabel(name(i) + " " + percent(value))
              }
            }
          }
          .onAppear { plotWidth = proxy.size.width }
          .onChange(of: proxy.size.width) { plotWidth = $0 }
        }
      }.frame(minHeight: compact ? 84 : 105, maxHeight: 187)
    }
  }
}

struct Metric: View {
  @ObservedObject var model: Monitor
  let index: Int
  let height: CGFloat
  var body: some View {
    let frame = model.frame
    let value = frame.sample.values[index]
    let tint = colors[index]
    let memory =
      (value.map { size(UInt64(Double(physical) * $0 / 100)) } ?? "—") + " / " + size(physical)
    let cpuCount =
      frame.cpuCores.isEmpty ? ProcessInfo.processInfo.processorCount : frame.cpuCores.count
    let gpuCount = frame.gpu.count.map { tr(" · \($0) 核", " · \($0) cores") } ?? ""
    let details = [
      tr("\(cpuCount) 个逻辑核心", "\(cpuCount) logical cores"),
      (frame.gpu.name ?? model.chip) + gpuCount, memory,
    ]
    VStack(alignment: .leading, spacing: MetricCardLayout.spacing(height)) {
      MetricHeader(title: index == 0 ? tr("处理器 CPU", "Processor (CPU)") : index == 1 ? tr("图形 GPU", "Graphics (GPU)") : titles[index],
        value: value, unavailable: index == 1 ? tr("不可用", "Unavailable") : tr("采样中", "Sampling"), tint: tint,
        symbol: symbols[index], height: height)
      Text(index == 2 ? tr("已用  ", "Used  ") + memory : details[index]).font(
        .system(size: 12, weight: .medium)
      )
      .foregroundColor(muted).lineLimit(1).minimumScaleFactor(0.75)
      Trend(series: frame.live[index]).frame(height: MetricCardLayout.trendHeight(height))
      Divider()
      if index == 2 {
        VStack(spacing: MetricCardLayout.compact(height) ? 5 : 8) {
          Trend(series: frame.memoryHistory)
          Divider()
          SwapMeter(usage: frame.swap)
        }
      } else {
        CoreBars(cpu: index == 0, frame: frame, compact: MetricCardLayout.compact(height))
      }
    }.metricCard(tint: tint, height: height)
  }
}

struct ShareMeter: View {
  let row: TaskRow
  let index: Int
  let capacity: MachineCapacity
  static func width(_ index: Int) -> CGFloat { index == 2 ? 232 : 136 }
  var body: some View {
    let value = capacity.share(row, index)
    if MachineCapacity.quietGPU(index, value) {
      QuietGPU(value: value).frame(width: Self.width(index), height: 23)
    } else {
      meter(value)
    }
  }

  private func meter(_ value: Double?) -> some View {
    let tint = colors[index]
    let label = value.map(MachineCapacity.label) ?? tr("等待采样", "Sampling")
    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
    return HStack(spacing: 8) {
      ZStack {
        shape.fill(value == nil ? ThemeColors.overlay.opacity(0.028) : tint.opacity(0.09))
        if let value {
          GeometryReader { geo in
            let length = geo.size.width * min(value, 100) / 100
            Rectangle().fill(tint.opacity(0.32))
              .overlay(alignment: .trailing) {
                Rectangle().fill(tint).frame(width: min(length, 2))
              }
              .frame(width: length)
          }.clipShape(shape)
        }
        shape.strokeBorder(
          value == nil ? ThemeColors.overlay.opacity(0.08) : tint.opacity(0.21), lineWidth: 0.75)
        Text(label).font(.system(size: 12, weight: .semibold, design: .monospaced))
          .foregroundColor(value == nil ? muted : ThemeColors.label)
          .shadow(color: ThemeColors.labelShadow, radius: 1)
      }.frame(width: 136, height: 23)
      if index == 2 {
        Text(size(row.ram)).code().foregroundColor(tint).lineLimit(1).minimumScaleFactor(0.8)
          .frame(width: 88, alignment: .trailing)
      }
    }.frame(width: Self.width(index))
      .help(
        [
          tr("进程 CPU 用量除以逻辑核心数", "CPU usage divided by logical core count"),
          tr("占整机 GPU 总容量", "Share of total GPU capacity"),
          tr(
            "进程常驻内存除以物理总内存，共享页可能重复计入",
            "Resident memory divided by physical RAM. Shared pages may be counted more than once."
          ),
        ][index]
      )
      .accessibilityElement(children: .combine)
      .accessibilityLabel(
        titles[index] + tr(" 整机占比 ", " share") + label + (index == 2 ? " " + size(row.ram) : ""))
  }
}
