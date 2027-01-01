import Foundation
import Darwin

func startupRegression() {
  let services = StartupReader.parseServices("""
  gui/501 = {
    services = {
      123 - test.running
      0 (pe) test.waiting
      42 - application.com.example.foreground.1
    }
  }
  """)
  precondition(services == ["test.running": 123, "test.waiting": 0])
  precondition(StartupReader.parseServices("unexpected output") == nil)
  precondition(!StartupReader.registrationVerified(label: "test.running", runtime: nil, registeredPathMatches: { preconditionFailure("Missing map must reject") }))
  precondition(!StartupReader.registrationVerified(label: "test.running", runtime: services, registeredPathMatches: { false }))
  precondition(StartupReader.registrationVerified(label: "absent", runtime: services, registeredPathMatches: { preconditionFailure("Absent verified map needs no path") }))
  precondition(StartupTrigger.parse(["MachServices": ["test": true]]).allSatisfy(\.onDemand))
  precondition(!StartupTrigger.parse(["RunAtLoad": true]).first!.onDemand)
  let disabled = StartupReader.parseDisabled("""
    disabled services = {
      "test.running" => disabled
      "test.waiting" => enabled
    }
  """)
  precondition(disabled == ["test.running": true, "test.waiting": false])
  precondition(StartupReader.state("test.running", plist: nil, map: disabled) == .disabled)
  precondition(StartupReader.run("test.running", map: services) == .running(123))
  precondition(StartupReader.run("test.waiting", map: services) == .waiting)
  precondition(StartupReader.run("absent", map: services) == .notRegistered)
  precondition(StartupReader.run("absent", map: nil) == .unknown)
  precondition(StartupReader.state("unknown", plist: nil, map: disabled) == .unknown)
  precondition(StartupReader.state("unknown", plist: [:], map: disabled) == .defaultNotDisabled)
  precondition(StartupTrigger.parse(["RunAtLoad": true, "StartInterval": 3600, "KeepAlive": ["SuccessfulExit": false], "WatchPaths": ["/sample"], "MachServices": ["test": true]]).count == 5)
  precondition(StartupTrigger.parse(["RunAtLoad": false, "KeepAlive": false]).isEmpty)
  let root = URL(fileURLWithPath: "/fixture/Library/LaunchAgents")
  let label = "com.google.GoogleUpdater.wake"
  let file = root.appendingPathComponent(label + ".plist")
  let dictionary: [String: Any] = ["Label": label, "ProgramArguments": ["/fixture/Library/Application Support/Google/GoogleUpdater/Current/GoogleUpdater.app/Contents/MacOS/GoogleUpdater", "--wake-all", "--enable-logging"]]
  precondition(StartupReader.googleUpdaterPolicy(label: label, file: file, scope: .userAgent, root: root, plist: dictionary, signature: { _ in true }))
  precondition(!StartupReader.googleUpdaterPolicy(label: label, file: file, scope: .globalAgent, root: root, plist: dictionary, signature: { _ in true }))
  precondition(!StartupReader.googleUpdaterPolicy(label: label, file: file, scope: .userAgent, root: root, plist: dictionary, signature: { _ in false }))
  var unsafe = dictionary; unsafe["ProgramArguments"] = ["/tmp/untrusted", "--wake-all"]
  precondition(!StartupReader.googleUpdaterPolicy(label: label, file: file, scope: .userAgent, root: root, plist: unsafe, signature: { _ in true }))
  unsafe = dictionary; unsafe["EnvironmentVariables"] = ["DYLD_INSERT_LIBRARIES": "/example"]
  precondition(!StartupReader.googleUpdaterPolicy(label: label, file: file, scope: .userAgent, root: root, plist: unsafe, signature: { _ in true }))
  var calls: [[String]] = []
  let gui = "gui/\(getuid())"
  func fake(_ args: [String]) -> StartupCommandResult {
    calls.append(args)
    if args.first == "print-disabled" {
      let state = calls.first?.first == "disable" ? "disabled" : "enabled"
      return StartupCommandResult(success: true, text: "disabled services = {\n\"com.google.GoogleUpdater.wake\" => \(state)\n}")
    }
    return StartupCommandResult(success: true, text: "")
  }
  precondition(StartupReader.verifiedChange(domain: gui, label: label, disabled: true, runner: fake))
  precondition(calls == [["disable", gui + "/" + label], ["print-disabled", gui]])
  calls = []
  precondition(StartupReader.verifiedChange(domain: gui, label: label, disabled: false, runner: fake))
  precondition(calls == [["enable", gui + "/" + label], ["print-disabled", gui]])
  calls = []
  precondition(!StartupReader.verifiedChange(domain: "system", label: label, disabled: true, runner: fake))
  precondition(!StartupReader.verifiedChange(domain: gui, label: "com.example.nas.mount", disabled: true, runner: fake))
  precondition(calls.isEmpty)
  precondition(!StartupReader.verifiedChange(domain: gui, label: label, disabled: true, runner: { _ in StartupCommandResult(success: false, text: "") }))
  let current = StartupReader.inventory()
  precondition(Set(current.items.map(\.id)).count == current.items.count)
  precondition(current.items.filter(\.controllable).allSatisfy { $0.scope == .userAgent && $0.label == label })
  print("Startup read-only inventory: \(current.items.count) observed records; \(current.items.filter(\.controllable).count) verified user updater controls. No live controls executed.")
  print("PASS startup status parser, trigger parsing, strict scope/signature/argument checks and live read-only inventory")
}
