import Foundation

enum Preferences {
  static let languageKey = "interfaceLanguage"
  static let thresholdKey = "menuLoadThreshold"
  static let thresholds = [80, 85, 90, 95]
  static func threshold(_ value: Int) -> Int { thresholds.contains(value) ? value : 90 }
  static let intervalKey = "samplingSeconds"
  static func interval(_ value: Int) -> Int { (3...10).contains(value) ? value : 3 }
  static func chinese(_ choice: String, preferred: String? = Locale.preferredLanguages.first)
    -> Bool
  {
    switch choice {
    case "zh": return true
    case "en": return false
    default:
      return preferred?.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first == "zh"
    }
  }
  static var useChinese: Bool {
    chinese(UserDefaults.standard.string(forKey: languageKey) ?? "auto")
  }
  static var version: String {
    let info = Bundle.main.infoDictionary
    let release = info?["CFBundleShortVersionString"] as? String ?? "1.4.1"
    let build = info?["CFBundleVersion"] as? String ?? "6"
    return "\(release) (\(build))"
  }
}
func tr(_ zh: String, _ en: String) -> String { Preferences.useChinese ? zh : en }
