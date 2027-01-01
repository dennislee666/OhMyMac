import SwiftUI

private struct Facts: View {
  let name, icon: String
  let color: Color
  let rows: [(String, String)]
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label(name, systemImage: icon).font(.headline).foregroundColor(color)
      ForEach(rows.indices, id: \.self) { i in
        HStack(alignment: .top) {
          Text(rows[i].0).foregroundColor(muted)
          Spacer(minLength: 12)
          Text(rows[i].1).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        if i + 1 < rows.count { Divider() }
      }
    }.padding(19).frame(maxWidth: .infinity, alignment: .topLeading).card()
  }
}
struct Information: View {
  @ObservedObject var model: Monitor
  @State private var showHealth = false
  @State private var info: Hardware?
  @State private var busy = false
  func refresh() {
    guard !busy else { return }
    busy = true
    DispatchQueue.global(qos: .utility).async {
      let result = Hardware()
      DispatchQueue.main.async {
        info = result
        busy = false
      }
    }
  }
  var body: some View {
    ScrollView {
      HStack {
        Label(tr("设备健康", "Device health"), systemImage: "heart.text.square").font(.headline).foregroundColor(mint)
        Text(tr("查看电池、温度、睡眠与活动参考", "Check battery, thermal state, sleep and activity")).font(.caption).foregroundColor(muted)
        Spacer()
        Button(tr("查看健康状态", "Check health")) { showHealth = true }.buttonStyle(.borderedProminent).tint(mint)
      }.padding(13).card()
      if let h = info {
        VStack(spacing: 16) {
          HStack(spacing: 20) {
            Image(systemName: h.name.lowercased().contains("mini") ? "macmini" : "desktopcomputer")
              .font(.system(size: 46)).foregroundColor(mint)
            VStack(alignment: .leading, spacing: 6) {
              Text(h.name).font(.system(size: 26, weight: .bold, design: .rounded))
              Text(h.model + "  ·  " + h.arch).foregroundColor(muted)
            }
            Spacer()
            Text(h.system).code(14)
            Button(action: refresh) { Image(systemName: "arrow.clockwise") }.disabled(busy).help(
              tr("刷新配置", "Refresh"))
          }.padding(20).background(
            LinearGradient(
              colors: [mint.opacity(0.10), .clear], startPoint: .leading, endPoint: .trailing),
            in: RoundedRectangle(cornerRadius: 16)
          ).card()
          HStack(alignment: .top, spacing: 16) {
            Facts(
              name: tr("硬件配置", "Hardware"), icon: "cpu", color: mint,
              rows: [
                (tr("处理器", "Processor"), h.chip), (tr("CPU 核心", "CPU cores"), h.cores),
                (tr("物理内存", "Physical RAM"), size(physical)), (tr("图形处理器", "Graphics"), h.gpu),
              ])
            Facts(
              name: tr("系统信息", "System"), icon: "macwindow", color: colors[1],
              rows: [
                (tr("系统版本", "OS version"), h.system), (tr("构建版本", "Build"), h.build),
                (tr("内核版本", "Kernel"), h.kernel),
                (tr("整机出厂日期", "Manufactured"), tr("无法获取", "Unavailable")),
              ])
          }
          VStack(alignment: .leading, spacing: 14) {
            HStack {
              Label(tr("存储空间", "Storage"), systemImage: "internaldrive").font(.headline)
                .foregroundColor(colors[2])
              Spacer()
              Text(tr("内置硬盘", "Internal drive")).foregroundColor(muted)
              Text(h.drives).textSelection(.enabled)
            }
            Divider()
            if let used = h.used {
              let ratio = Double(used) / Double(h.capacity)
              HStack {
                Text(tr("启动磁盘数据卷 · ", "Startup volume · ") + h.format)
                Spacer()
                Text(tr("已用 ", "Used ") + percent(ratio * 100)).code(14).foregroundColor(colors[2])
              }
              GeometryReader { geo in
                Capsule().fill(ThemeColors.overlay.opacity(0.1)).overlay(alignment: .leading) {
                  Capsule().fill(
                    LinearGradient(
                      colors: [colors[1], colors[2]], startPoint: .leading, endPoint: .trailing)
                  ).frame(width: geo.size.width * ratio)
                }
              }.frame(height: 9)
              HStack {
                Text(tr("已用 ", "Used ") + Hardware.storage(used))
                Spacer()
                Text(tr("可用 ", "Free ") + Hardware.storage(h.available))
                Spacer()
                Text(tr("总计 ", "Total ") + Hardware.storage(h.capacity))
              }.monospacedDigit()
            } else {
              Text(tr("无法读取数据卷容量", "Volume capacity unavailable"))
            }
          }.padding(19).card()
          Text(
            tr(
              "系统没有提供可验证的整机生产日期。容量按十进制 GB 计算，数据卷可能与其他 APFS 卷共享空间。",
              "No verified manufacturing date. Disk sizes use decimal GB. APFS volumes may share capacity."
            )
          )
          .font(.caption).foregroundColor(muted).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(2)
      } else {
        ProgressView(tr("正在读取本机配置…", "Reading hardware…")).padding(.top, 140)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity).onAppear { if info == nil { refresh() } }
      .sheet(isPresented: $showHealth) {
        VStack(spacing: 0) {
          DeviceHealthView(model: model)
          Button(tr("关闭", "Close")) { showHealth = false }.keyboardShortcut(.cancelAction).padding(10)
        }.frame(width: 850, height: 590).background(panelColor)
      }
  }
}
