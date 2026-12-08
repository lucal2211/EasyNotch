import Foundation

/// Looks up a localized UI string. Keys are the English texts.
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// Localized format string, e.g. `LF("%d items", 3)`.
func LF(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), arguments: args)
}

/// UI language. `.system` follows the macOS language settings.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case german = "de"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("System")
        case .english: return "English"
        case .german: return "Deutsch"
        }
    }

    /// Stored in the app's own AppleLanguages default, which macOS reads at launch.
    static var current: AppLanguage {
        get {
            guard let raw = UserDefaults.standard.string(forKey: "appLanguage") else { return .system }
            return AppLanguage(rawValue: raw) ?? .system
        }
        set {
            let defaults = UserDefaults.standard
            if newValue == .system {
                defaults.removeObject(forKey: "appLanguage")
                defaults.removeObject(forKey: "AppleLanguages")
            } else {
                defaults.set(newValue.rawValue, forKey: "appLanguage")
                defaults.set([newValue.rawValue], forKey: "AppleLanguages")
            }
        }
    }
}
