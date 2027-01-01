import Foundation
import IOKit.ps

func deviceHealthRegression() {
  let ups: [String: Any] = [kIOPSTypeKey: kIOPSUPSType, kIOPSCurrentCapacityKey: 50, kIOPSMaxCapacityKey: 100]
  precondition(DeviceBattery.interpret(sources: [ups], smart: ["BatteryInstalled": true]).presence == .absent)
  precondition(DeviceBattery.interpret(sources: [], smart: ["BatteryInstalled": false, "MaxCapacity": 0]).presence == .absent)
  precondition(DeviceBattery.interpret(sources: nil, smart: nil).presence == .unknown)
  let source: [String: Any] = [kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSIsPresentKey: true,
    kIOPSCurrentCapacityKey: 0, kIOPSMaxCapacityKey: 100, kIOPSIsChargingKey: false, kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue]
  let pack: [String: Any] = ["BatteryInstalled": true, "DesignCapacity": 5000, "AppleRawMaxCapacity": 4500, "CycleCount": 211]
  let battery = DeviceBattery.interpret(sources: [source], smart: pack)
  precondition(battery.presence == .present && battery.chargePercent == 0 && battery.capacityHealthPercent == 90 && battery.cycles == 211)
  precondition(DeviceBattery.interpret(sources: [source], smart: ["BatteryInstalled": true, "DesignCapacity": 5000, "MaxCapacity": 100]).capacityHealthPercent == nil)
  var invalid = source; invalid[kIOPSCurrentCapacityKey] = 110
  precondition(DeviceBattery.interpret(sources: [invalid], smart: nil).chargePercent == nil)
  precondition(DeviceBattery.interpret(sources: [source, source], smart: pack).presence == .unknown)
  precondition(DeviceThermal(.nominal) == .nominal && !DeviceThermal(.fair).attention && DeviceThermal(.serious).attention && DeviceThermal(.critical).attention)
  let text = """
  Assertion status system-wide:
      UserIsActive 1
      PreventUserIdleDisplaySleep 0
      PreventSystemSleep 0
      PreventUserIdleSystemSleep 1
  Listed by owning process:
    pid 123(Sample Helper): [0xabc] 02:01:02 PreventUserIdleSystemSleep named: "Sample sync"
    pid 124(Sample App): [0xdef] 00:00:00 UserIsActive named: "Activity"
    pid 125(Sample): malformed
  Kernel Assertions: 0x100=EXAMPLE
  """
  let report = SleepReport.parse(text)
  precondition(report.readable && report.assertions.count == 2 && report.assertions.first?.owner == "Sample Helper")
  precondition(report.assertions.first?.reason == "Sample sync" && report.assertions.first?.blocksSleep == true)
  precondition(report.assertions.last?.blocksSleep == false && report.skippedOwnerLines == 1 && report.activeSleepStatus == true && report.kernelReported)
  precondition(!SleepReport.parse("unreadable").readable && SleepReport.parse("unreadable").activeSleepStatus == nil)
  let quiet = SleepReport.parse("""
  Assertion status system-wide:
    PreventSystemSleep 0
    PreventUserIdleSystemSleep 0
    PreventUserIdleDisplaySleep 0
  Listed by owning process:
  Kernel Assertions: 0x0
  """)
  precondition(quiet.activeSleepStatus == false)
  precondition(SleepReport(readable: true, summary: quiet.summary, assertions: [], skippedOwnerLines: 0, kernelReported: true).activeSleepStatus == nil)
  var legacy = quiet.summary
  legacy["NoIdleSleepAssertion"] = 1
  precondition(SleepReport(readable: true, summary: legacy, assertions: [], skippedOwnerLines: 0, kernelReported: false).activeSleepStatus == true)
  let rows = [TaskRow(pid: 1, born: 1, name: "Fixture running", ram: 0, cpu: 200, gpu: nil, allowed: false),
    TaskRow(pid: 2, born: 1, name: "Fixture missing", ram: 0, cpu: nil, gpu: nil, allowed: false),
    TaskRow(pid: 3, born: 1, name: "Fixture invalid", ram: 0, cpu: -30, gpu: nil, allowed: false)]
  let ranked = DeviceCPUActivity.top(rows, threads: 10)
  precondition(ranked.count == 1 && ranked.first?.percent == 20)
  precondition(DeviceCPUActivity.top(rows, threads: 0).isEmpty)
  let actual = DeviceHealthSnapshot.read()
  print("Device health read-only: internal battery \(actual.battery.presence), thermal \(actual.thermal), power assertions readable \(actual.sleep.readable); \(actual.sleep.assertions.count) owner rows. No changes.")
  print("PASS battery presence/valid zero/raw capacity separation, thermal mapping, sleep ownership/parser and CPU activity proxy")
}
