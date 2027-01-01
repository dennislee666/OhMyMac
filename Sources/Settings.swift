import SwiftUI

struct SettingsPage: View {
  @ObservedObject var model: Monitor
  @Binding var language: String
  @Binding var theme: String
  @AppStorage(Preferences.thresholdKey) private var threshold = 90
  var body: some View {
    ScrollView {
    VStack(alignment: .leading, spacing: 14) {
      Text(tr("设置", "Settings")).font(.title2.bold())
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          Label(tr("采样间隔", "Sampling interval"), systemImage: "timer").font(.headline)
            .foregroundColor(mint)
          Spacer()
          Text(tr("每 \(model.seconds) 秒", "Every \(model.seconds) seconds")).code(14)
        }
        Picker("", selection: Binding(get: { model.seconds }, set: { model.setInterval($0) })) {
          ForEach(3...10, id: \.self) { n in Text(tr("\(n) 秒", "\(n) s")).tag(n) }
        }.labelsHidden().pickerStyle(.segmented)
        Text(
          tr(
            "同步调整整机、进程和趋势图的采样间隔。间隔越长，越容易错过短时峰值。",
            "Applies to system metrics, processes and trends. Longer intervals can miss short peaks."
          )
        ).foregroundColor(muted)
      }.padding(18).card()
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Image(nsImage: AppleMark.red)
          Text(tr("菜单栏负载提醒", "Menu bar load alert")).font(.headline)
          Spacer()
          Button(tr("预览 4 秒", "Preview for 4 s")) { model.previewAlert?() }
        }
        Picker(tr("提醒阈值", "Alert threshold"), selection: $threshold) {
          ForEach(Preferences.thresholds, id: \.self) { n in Text("\(n)%").tag(n) }
        }.labelsHidden().pickerStyle(.segmented)
        Text(
          tr(
            "关闭窗口后仍会监测。CPU、GPU 或内存达到阈值时苹果图标闪红，降至 \(threshold-5)% 以下后恢复。",
            "Monitoring continues with the window closed. The apple flashes red for CPU, GPU or memory at the threshold and resets below \(threshold-5)%."
          )
        )
        .foregroundColor(muted).font(.callout).fixedSize(horizontal: false, vertical: true)
      }.padding(18).card()
      VStack(alignment: .leading, spacing: 14) {
        Label(tr("界面语言", "Language"), systemImage: "globe").font(.headline).foregroundColor(
          colors[1])
        Picker("", selection: $language) {
          Text(tr("跟随系统", "System default")).tag("auto")
          Text("中文").tag("zh")
          Text("English").tag("en")
        }.labelsHidden().pickerStyle(.segmented)
        Text(
          tr(
            "跟随系统时，中文系统使用中文，其他系统使用英文。",
            "System default uses Chinese for Chinese systems and English for all others.")
        ).foregroundColor(muted)
      }.padding(18).card()
      VStack(alignment: .leading, spacing: 12) {
        Label(tr("外观", "Appearance"), systemImage: "circle.lefthalf.filled")
          .font(.headline).foregroundColor(mint)
        Picker("", selection: Binding(get: { ThemeMode.resolved(theme).rawValue }, set: { theme = $0 })) {
          Text(tr("深色", "Dark")).tag(ThemeMode.dark.rawValue)
          Text(tr("浅色", "Light")).tag(ThemeMode.light.rawValue)
        }.labelsHidden().pickerStyle(.segmented)
        Text(tr("立即切换并记住选择。首次使用默认深色。", "Changes apply immediately and are remembered. Dark is the initial default."))
          .foregroundColor(muted).font(.callout)
      }.padding(18).card()
      HStack {
        Image(nsImage: AppleMark.normal).foregroundColor(mint)
        Text("OhMyMac").font(.headline).foregroundColor(mint)
        Spacer()
        Text(tr("软件版本", "Version")).foregroundColor(muted)
        Text(Preferences.version).code(14)
      }.padding(18).card()
    }.padding(4)
    }
  }
}
