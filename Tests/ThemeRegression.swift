import Foundation

func themeRegression() {
  precondition(Preferences.versionLabel(release: "1.0.0", build: "11") == "1.0 (11)")
  precondition(Preferences.versionLabel(release: "1.2.3", build: "12") == "1.2.3 (12)")
  precondition(ThemeMode.resolved(nil) == .dark)
  precondition(ThemeMode.resolved("") == .dark)
  precondition(ThemeMode.resolved("system") == .dark)
  precondition(ThemeMode.resolved("invalid") == .dark)
  precondition(ThemeMode.resolved("dark") == .dark)
  precondition(ThemeMode.resolved("light") == .light)
  precondition(ThemeMode.allCases.count == 2)
  let name = "OhMyMac.ThemeFixture." + UUID().uuidString
  guard let defaults = UserDefaults(suiteName: name) else { preconditionFailure("Cannot create isolated preferences") }
  defer { defaults.removePersistentDomain(forName: name) }
  precondition(ThemeMode.current(defaults: defaults) == .dark)
  ThemeMode.light.save(defaults: defaults)
  precondition(ThemeMode.current(defaults: defaults) == .light)
  ThemeMode.dark.save(defaults: defaults)
  precondition(ThemeMode.current(defaults: defaults) == .dark)
  defaults.set("invalid", forKey: Preferences.themeKey)
  precondition(ThemeMode.current(defaults: defaults) == .dark)
  print("PASS dark default, exactly two theme choices, isolated light/dark persistence and invalid value fallback")
}
