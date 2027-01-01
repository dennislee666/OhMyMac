import Foundation

func diagnosisRegression() {
  let now = Date()
  let old = now.addingTimeInterval(-30)
  let birth = UInt64(old.timeIntervalSince1970 * 1_000_000)
  let task = TaskRow(pid: 999, born: birth, name: "Synthetic job", ram: 1_000_000, cpu: 50, gpu: nil, allowed: false)
  let samples = (0...10).map { Sample(date: now.addingTimeInterval(Double($0 - 10) * 3), values: [96, 90, 99], cadence: 3) }
  let disk = DiskFrame(devices: [], network: [], usage: nil, points: [DiskFrame.totalID: [
    DiskPoint(date: now.addingTimeInterval(-3), rate: DiskRate(read: 4, write: 5)),
    DiskPoint(date: now, rate: DiskRate(read: 7, write: 9))
  ]])
  let frame = Frame(samples, tasks: [task], gpu: GPUReading(stats: ["Device Utilization %": 90]), swap: SwapUsage(used: 8_000_000_000, total: 8_000_000_000), disk: disk)
  func finding(_ r: DiagnosisReport, _ k: DiagnosisKind) -> DiagnosisSeverity { r.findings.first { $0.kind == k }!.severity }
  let normalMemory = DiagnosisAnalyzer.analyze(frame: frame, pressure: .normal, startup: VolumeUsage(capacity: 100_000_000_000, available: 2_000_000_000, format: "APFS"), now: now)
  precondition(finding(normalMemory, .cpu) == .high && finding(normalMemory, .gpu) == .high)
  // Even 99% RAM with all swap occupied cannot override a verified normal memory pressure.
  precondition(finding(normalMemory, .memory) == .normal)
  precondition(finding(normalMemory, .diskSpace) == .high)
  precondition(finding(normalMemory, .diskIO) == .information && finding(normalMemory, .network) == .unknown)
  precondition(normalMemory.concerns == 3 && normalMemory.cpuProcesses.first?.name == "Synthetic job")
  precondition(abs((normalMemory.cpuProcesses.first?.runningFor ?? 0) - 30) < 1)
  let unverified = DiagnosisAnalyzer.analyze(frame: frame, pressure: nil, startup: nil, now: now.addingTimeInterval(20))
  precondition(finding(unverified, .cpu) == .unknown && finding(unverified, .gpu) == .unknown)
  precondition(finding(unverified, .memory) == .unknown && finding(unverified, .diskSpace) == .unknown)
  precondition(finding(unverified, .diskIO) == .unknown && unverified.cpuProcesses.isEmpty)
  let single = Frame([Sample(date: now, values: [99, nil, 20], cadence: 3)])
  let criticalMemory = DiagnosisAnalyzer.analyze(frame: single, pressure: .critical,
    startup: VolumeUsage(capacity: 100_000_000_000, available: 30_000_000_000, format: "APFS"), now: now)
  precondition(finding(criticalMemory, .cpu) == .attention && finding(criticalMemory, .memory) == .high)
  precondition(finding(criticalMemory, .diskSpace) == .normal)
  let gapSamples = [Sample(date: now.addingTimeInterval(-30), values: [99, nil, nil], cadence: 3),
                    Sample(date: now.addingTimeInterval(-3), values: [99, nil, nil], cadence: 3),
                    Sample(date: now, values: [99, nil, nil], cadence: 3)]
  let gap = DiagnosisAnalyzer.utilization(gapSamples, index: 0, current: 99, now: now)
  precondition(gap.highSampleSpan == 3 && DiagnosisAnalyzer.loadSeverity(gap) == .attention)
  let missing = [Sample(date: now.addingTimeInterval(-6), values: [99, nil, nil], cadence: 3),
                 Sample(date: now.addingTimeInterval(-3), values: [nil, nil, nil], cadence: 3),
                 Sample(date: now, values: [99, nil, nil], cadence: 3)]
  precondition(DiagnosisAnalyzer.utilization(missing, index: 0, current: 99, now: now).highSampleSpan == 0)
  precondition(DiagnosisMemoryPressure(rawValue: 3) == nil)
  let level = DiagnosisMemoryPressure.read()
  print("Diagnosis regression: high-sample duration/gaps/stale data, normal RAM despite full swap, verified pressure, disk thresholds and I/O scope, process age and unavailable network passed; live memory pressure readable: \(level != nil)")
}
