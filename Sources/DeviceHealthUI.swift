import SwiftUI

struct DeviceHealthView: View {
  @ObservedObject var model: Monitor
  @StateObject private var reader: DeviceHealthReader
  let fixture: Bool
  init(model: Monitor, fixture: Bool = false) {
    self.model = model
    self.fixture = fixture
    _reader = StateObject(wrappedValue: DeviceHealthReader(fixture: fixture))
  }
  private var activity: [DeviceCPUActivity] {
    if fixture { return [
      DeviceCPUActivity(id: "fixture-1", name: tr("示例编辑器", "Sample Editor"), percent: 18.2),
      DeviceCPUActivity(id: "fixture-2", name: tr("示例浏览器", "Sample Browser"), percent: 5.7),
      DeviceCPUActivity(id: "fixture-3", name: tr("示例播放器", "Sample Player"), percent: 2.3)
    ] }
    return DeviceCPUActivity.top(model.tasks, threads: MachineCapacity.current.threads)
  }
  private func value(_ title: String, _ content: String) -> some View {
    HStack {
      Text(title).foregroundColor(muted)
      Spacer(minLength: 8)
      Text(content).multilineTextAlignment(.trailing).monospacedDigit()
    }.font(.caption)
  }
  private func percentValue(_ amount: Double?) -> String {
    amount.map { String(format: "%.1f%%", $0) } ?? "—"
  }
  private func batteryStatus(_ battery: DeviceBattery) -> String {
    switch battery.presence {
    case .absent: return tr("无内置电池", "No internal battery")
    case .unknown: return tr("电池信息不可用", "Battery information unavailable")
    case .present:
      if battery.charging == true { return tr("正在充电", "Charging") }
      if battery.onAC == true { return tr("接入电源", "Connected to power") }
      if battery.onAC == false { return tr("使用电池供电", "On battery power") }
      return tr("已检测到电池", "Battery detected")
    }
  }
  private func healthText(_ battery: DeviceBattery) -> String {
    if let condition = battery.condition, !condition.isEmpty {
      switch condition {
      case "Check Battery": return tr("系统建议检查电池", "System advises checking battery")
      case "Permanent Battery Failure": return tr("系统报告电池故障", "System reports battery failure")
      default: return condition
      }
    }
    guard let health = battery.health, !health.isEmpty else { return "—" }
    switch health {
    case "Good": return tr("良好", "Good")
    case "Fair": return tr("一般", "Fair")
    case "Poor": return tr("较差", "Poor")
    default: return health
    }
  }
  private func batteryCard(_ battery: DeviceBattery) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      Label(tr("电池与供电", "Battery & power"), systemImage: "battery.75percent")
        .font(.headline).foregroundColor(mint)
      Text(batteryStatus(battery)).font(.system(size: 17, weight: .semibold))
      if battery.presence == .present {
        value(tr("当前电量", "Current charge"), percentValue(battery.chargePercent))
        if let charge = battery.chargePercent {
          GeometryReader { geo in
            Capsule().fill(ThemeColors.overlay.opacity(0.09)).overlay(alignment: .leading) {
              Capsule().fill(mint).frame(width: geo.size.width * charge / 100)
            }
          }.frame(height: 7)
        }
        value(tr("电池容量健康估算", "Capacity health estimate"), percentValue(battery.capacityHealthPercent))
        value(tr("充电循环次数", "Cycle count"), battery.cycles.map(String.init) ?? "—")
        value(tr("系统报告状态", "System-reported health"), healthText(battery))
        Text(tr("容量比仅在驱动同时提供同单位原始容量与设计容量时显示，不等同于系统设置的最大容量。", "Capacity ratio requires comparable raw and design capacity from the battery driver; it is not the System Settings maximum capacity value."))
          .font(.caption2).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
      } else {
        Text(battery.presence == .absent
          ? tr("系统未检测到内置电池。台式 Mac 不适用电池健康指标。", "The system reports no internal battery. Battery health does not apply to desktop Macs.")
          : tr("系统未提供可核实的电池信息；不会把缺测显示为 0%。", "No verified battery data; missing values are not presented as 0%."))
          .font(.caption).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
      }
    }.padding(14).frame(maxWidth: .infinity, alignment: .topLeading).card()
  }
  private func thermalCard(_ thermal: DeviceThermal) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(tr("散热与温度", "Heat & cooling"), systemImage: "thermometer.medium")
        .font(.headline).foregroundColor(colors[2])
      Text(thermal.title).font(.system(size: 17, weight: .semibold)).foregroundColor(thermal.attention ? ThemeColors.warning : ThemeColors.label)
      Text(tr("macOS 热压力等级（非摄氏温度）", "macOS thermal pressure level (not a temperature)"))
        .font(.caption2).foregroundColor(muted)
      value(tr("CPU/GPU 温度", "CPU/GPU temperature"), tr("无可靠读数", "Not available"))
      value(tr("风扇转速", "Fan RPM"), tr("无可靠读数", "Not available"))
      Text(tr("当前没有可核实的公共传感器接口，因此不估算温度或转速，也不使用私有 SMC 或管理员命令。", "No verified public temperature or fan interface is available. Values are not estimated; no private SMC or administrator commands are used."))
        .font(.caption2).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
      if thermal.attention {
        Label(tr("系统报告热压力升高，请留意负载和散热。", "macOS reports elevated thermal pressure; review load and cooling."), systemImage: "exclamationmark.triangle.fill")
          .font(.caption).foregroundColor(ThemeColors.warning)
      }
    }.padding(14).frame(maxWidth: .infinity, alignment: .topLeading).card()
  }
  private func sleepCard(_ report: SleepReport) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label(tr("睡眠与唤醒", "Sleep & wake"), systemImage: "moon.zzz")
          .font(.headline).foregroundColor(mint)
        Spacer()
        if let active = report.activeSleepStatus {
          Text(active ? tr("有睡眠限制", "Sleep restrictions active") : tr("未发现明确限制", "No explicit restriction detected"))
            .font(.caption.weight(.medium)).foregroundColor(active ? ThemeColors.warning : muted)
        } else { Text(tr("状态未知", "State unknown")).font(.caption).foregroundColor(muted) }
      }
      Text(tr("应用可能为播放、同步、远程访问等正常任务保持唤醒。这些不是故障，应用只读显示系统声明，不释放或关闭它们。", "Apps may legitimately keep the Mac awake for playback, sync or remote sessions. Assertions are not faults and are shown read-only; none are released or disabled."))
        .font(.caption2).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
      if !report.readable {
        Text(tr("无法读取当前电源声明。", "Current power assertions could not be read.")).font(.caption).foregroundColor(muted)
      } else {
        ForEach(report.assertions.sorted { $0.blocksSleep && !$1.blocksSleep }) { item in
          HStack(alignment: .top, spacing: 8) {
            Circle().fill(item.blocksSleep ? ThemeColors.warning : muted).frame(width: 7, height: 7).padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
              HStack(spacing: 5) {
                Text(item.owner).font(.caption.weight(.semibold)).lineLimit(1)
                Text("PID \(item.pid)").code(10).foregroundColor(muted)
              }
              Text(item.reason.isEmpty ? item.kind : item.reason).font(.caption2).foregroundColor(muted).lineLimit(2).textSelection(.enabled)
            }
            Spacer(minLength: 8)
            Text(item.effect).font(.caption2).foregroundColor(item.blocksSleep ? ThemeColors.warning : muted)
              .frame(width: 140, alignment: .trailing).multilineTextAlignment(.trailing)
          }.padding(.vertical, 3)
          Divider()
        }
        if report.assertions.isEmpty {
          Text(tr("没有解析到当前拥有者记录。", "No owning-process entries were parsed.")).font(.caption2).foregroundColor(muted)
        }
        if report.skippedOwnerLines > 0 || report.kernelReported {
          Text(tr("另有 \(report.skippedOwnerLines) 条无法解析的拥有者记录；内核声明：", "\(report.skippedOwnerLines) owner rows could not be parsed; kernel assertions: ") +
            (report.kernelReported ? tr("系统有记录（不判定为阻止睡眠）", "reported (not classified as sleep blockers)") : tr("无已识别记录", "none reported")))
            .font(.caption2).foregroundColor(muted)
        }
      }
    }.padding(14).frame(maxWidth: .infinity, alignment: .topLeading).card()
  }
  private var activityCard: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(tr("当前 CPU 活动（耗电参考）", "Current CPU activity (energy context)"), systemImage: "bolt.circle")
        .font(.headline).foregroundColor(colors[1])
      Text(tr("仅按当前 CPU 占整机逻辑核心的比例排序，不是能耗、瓦特或异常耗电结论。没有可靠的每进程电量读数。", "Ranked by current CPU share of all logical cores. Not energy use, watts or a diagnosis of abnormal drain. Reliable per-process energy readings are unavailable."))
        .font(.caption2).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
      if activity.isEmpty {
        Text(tr("当前暂无可信进程 CPU 样本。", "No verified process CPU samples yet.")).font(.caption).foregroundColor(muted)
      }
      ForEach(activity) { row in
        HStack(spacing: 8) {
          Text(row.name).font(.caption).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
          GeometryReader { geo in
            Capsule().fill(ThemeColors.overlay.opacity(0.08)).overlay(alignment: .leading) {
              Capsule().fill(colors[1].opacity(0.75)).frame(width: geo.size.width * row.percent / 100)
            }
          }.frame(width: 95, height: 6)
          Text(percentValue(row.percent)).code(11).frame(width: 55, alignment: .trailing)
        }
      }
      if !fixture { Text(tr("CPU 样本：", "CPU sample: ") + model.frame.sample.date.formatted(date: .omitted, time: .standard)).font(.caption2).foregroundColor(muted) }
    }.padding(14).frame(maxWidth: .infinity, alignment: .topLeading).card()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Label(tr("设备健康", "Device health"), systemImage: "heart.text.square.fill")
            .font(.title2.bold()).foregroundColor(mint)
          Text(tr("系统真实状态 · 只读诊断 · 不修改设备设置", "System readings · read-only checks · no settings changes")).font(.caption).foregroundColor(muted)
        }
        Spacer()
        if reader.loading { ProgressView().controlSize(.small) }
        Button(tr("刷新健康状态", "Refresh health")) { reader.refresh() }.disabled(reader.loading || fixture)
      }
      if let snapshot = reader.snapshot {
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) { batteryCard(snapshot.battery); thermalCard(snapshot.thermal) }
            HStack(alignment: .top, spacing: 12) { sleepCard(snapshot.sleep); activityCard }
            Text(tr("电池、热压力、睡眠状态读取于 ", "Battery, thermal and sleep readings at ") + snapshot.checked.formatted(date: .omitted, time: .standard))
              .font(.caption2).foregroundColor(muted)
          }.padding(.bottom, 8)
        }
      } else {
        VStack(spacing: 10) {
          if reader.loading { ProgressView() }
          Text(tr("正在读取设备健康状态…", "Reading device health…")).foregroundColor(muted)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }.padding(14).background(panelColor).foregroundColor(ThemeColors.label)
      .onAppear { if reader.snapshot == nil { reader.refresh() } }
  }
}
