import Foundation

func themeRegression() {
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
