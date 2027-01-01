import SwiftUI

struct SettingsPage: View {
  @ObservedObject var model: Monitor
  @Binding var language: String
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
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
      }.padding(22).card()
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
      }.padding(22).card()
      HStack {
        Label("OhMyMac", systemImage: "waveform.path.ecg").font(.headline).foregroundColor(mint)
        Spacer()
        Text(tr("软件版本", "Version")).foregroundColor(muted)
        Text(Preferences.version).code(14)
      }.padding(22).card()
      Spacer()
    }.padding(4)
  }
}
