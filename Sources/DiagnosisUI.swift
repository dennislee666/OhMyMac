import SwiftUI

private extension DiagnosisSeverity {
  var tint: Color {
    switch self {
    case .normal: return mint
    case .attention: return ThemeColors.warning
    case .high: return ThemeColors.danger
    case .unknown: return muted
    case .information: return ThemeColors.blue
    }
  }
  var label: String {
    switch self {
    case .normal: return tr("当前未见明显压力", "No clear pressure now")
    case .attention: return tr("值得关注", "Worth checking")
    case .high: return tr("优先检查", "Check first")
    case .unknown: return tr("尚未核实", "Not verified")
    case .information: return tr("实测，不能判定瓶颈", "Measured, bottleneck unproven")
    }
  }
}
private struct DiagnosisFindingCard: View {
  let finding: DiagnosisFinding
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 8) {
        Label(finding.title, systemImage: finding.kind.icon).font(.system(size: 13, weight: .semibold))
        Spacer(minLength: 8)
        Text(finding.severity.label).font(.caption.weight(.medium)).foregroundColor(finding.severity.tint)
      }
      ForEach(Array(finding.evidence.enumerated()), id: \.offset) { _, evidence in
        Text(evidence).font(.caption).foregroundColor(ThemeColors.label.opacity(0.87)).fixedSize(horizontal: false, vertical: true)
      }
      Divider().opacity(0.45)
      Text(finding.advice).font(.caption).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
    }.padding(12).frame(maxWidth: .infinity, alignment: .topLeading).card()
  }
}
private struct DiagnosisProcessList: View {
  let rows: [DiagnosisProcess]
  let cpu: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(cpu ? tr("当前 CPU 占用靠前的进程", "Current CPU-heavy processes") : tr("当前内存占用靠前的进程", "Current memory-heavy processes")).font(.system(size: 13, weight: .semibold))
      if rows.isEmpty {
        Text(tr("暂无可核实的当前进程数据。", "No verified current process data.")).font(.caption).foregroundColor(muted)
      }
      ForEach(rows) { row in
        HStack {
          VStack(alignment: .leading, spacing: 3) {
            Text(row.name).lineLimit(1).font(.system(size: 12, weight: .medium))
            Text(tr("PID \(row.pid) · 启动以来 \(DiagnosisAnalyzer.elapsed(row.runningFor))", "PID \(row.pid) · running for \(DiagnosisAnalyzer.elapsed(row.runningFor))"))
              .font(.caption2).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
          }
          Spacer()
          Text(cpu ? percent(row.cpuShare) : size(row.ram)).code(12).foregroundColor(cpu ? mint : colors[2])
        }
      }
      Text(cpu
        ? tr("百分比按整机 CPU 计；运行时长不是持续高负载时长。", "CPU share of the whole machine; process age is not high-load duration.")
        : tr("仅为当前 RSS，可能含共享页；不是持续内存压力。", "Current RSS, possibly shared pages; not sustained memory pressure."))
        .font(.caption2).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
    }.padding(12).frame(maxWidth: .infinity, alignment: .topLeading).card()
  }
}
struct DiagnosisView: View {
  @ObservedObject var model: Monitor
  var fixture: DiagnosisInputs? = nil
  @Environment(\.dismiss) private var dismiss
  @State private var report: DiagnosisReport?
  @State private var checking = false
  @State private var job: Task<Void, Never>?
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text(tr("一键诊断", "One-click diagnosis")).font(.title2.weight(.semibold))
          Text(tr("只读取系统资源，说明原因与下一步；不会自动退出应用或删除文件。", "Read-only resource check with explanations. Never quits apps or deletes files."))
            .font(.caption).foregroundColor(muted)
        }
        Spacer()
        Button(tr("重新诊断", "Check again")) { refresh() }.disabled(checking)
        Button(tr("关闭", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      if let report {
        HStack {
          VStack(alignment: .leading, spacing: 4) {
            Text(report.summary).font(.headline).foregroundColor(report.concerns > 0 ? ThemeColors.warning : mint)
            Text(tr("诊断时间：", "Checked: ") + report.checkedAt.formatted(date: .omitted, time: .standard))
              .font(.caption).foregroundColor(muted)
            if let snapshot = report.snapshotAt {
              Text(tr("资源/进程快照：", "Resource/process snapshot: ") + snapshot.formatted(date: .omitted, time: .standard))
                .font(.caption2).foregroundColor(muted)
            } else { Text(tr("资源快照尚未取得或已过期", "Resource snapshot unavailable or stale")).font(.caption2).foregroundColor(muted) }
          }
          Spacer()
          if report.unknown > 0 {
            Text(tr("\(report.unknown) 项尚未核实", "\(report.unknown) unverified")).font(.caption).foregroundColor(muted)
          }
          if checking { ProgressView().controlSize(.small) }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
        ScrollView {
          VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top)], alignment: .leading, spacing: 10) {
              ForEach(report.findings) { item in DiagnosisFindingCard(finding: item) }
            }
            HStack(alignment: .top, spacing: 10) {
              DiagnosisProcessList(rows: report.cpuProcesses, cpu: true)
              DiagnosisProcessList(rows: report.memoryProcesses, cpu: false)
            }
            Text(tr("本报告只反映当前及近 60 秒的可核实样本。不能据此确定硬件故障、网络速度、某进程持续负载或全部卡顿原因。", "This report uses verified current and recent 60-second samples only. It does not establish hardware faults, internet speed, sustained process load, or every cause of slowdown."))
              .font(.caption2).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
          }.padding(.bottom, 4)
        }
      } else {
        VStack(spacing: 12) {
          ProgressView()
          Text(tr("读取最新资源快照和原生内存压力…", "Reading resource snapshot and native memory pressure…")).font(.caption).foregroundColor(muted)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }.padding(16).frame(width: 850, height: 590).background(panelColor).foregroundColor(ThemeColors.label)
      .onAppear { refresh() }
      .onDisappear { job?.cancel(); job = nil; checking = false }
  }
  private func refresh() {
    guard !checking else { return }
    checking = true
    let snapshot = model.frame
    if let fixture {
      report = DiagnosisAnalyzer.analyze(frame: snapshot, pressure: fixture.pressure, startup: fixture.startup, now: fixture.measuredAt)
      checking = false
      return
    }
    job = Task {
      let inputs = await Task.detached(priority: .utility) { DiagnosisInputs.read() }.value
      guard !Task.isCancelled else { return }
      report = DiagnosisAnalyzer.analyze(frame: snapshot, pressure: inputs.pressure, startup: inputs.startup, now: inputs.measuredAt)
      checking = false
      job = nil
    }
  }
}
