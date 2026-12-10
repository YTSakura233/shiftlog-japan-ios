import Foundation
import Synchronization

enum AppLanguage: String, CaseIterable, Identifiable {
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case japanese = "ja"
    case korean = "ko"
    case english = "en"

    var id: String { rawValue }

    var nativeName: String {
        switch self {
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .japanese: "日本語"
        case .korean: "한국어"
        case .english: "English"
        }
    }

    static func preferred(for locale: Locale = .current) -> AppLanguage {
        let identifier = locale.identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        if identifier.hasPrefix("zh-hant") || identifier.hasPrefix("zh-tw") || identifier.hasPrefix("zh-hk") || identifier.hasPrefix("zh-mo") {
            return .traditionalChinese
        }
        if identifier.hasPrefix("zh") { return .simplifiedChinese }
        if identifier.hasPrefix("ja") { return .japanese }
        if identifier.hasPrefix("ko") { return .korean }
        return .english
    }
}

enum AppLocalization {
    private static let current = Mutex<Locale>(.current)
    private static let bundles = Mutex<[String: Bundle]>([:])

    /// The in-app language. `RootView` keeps it in step with `UserSettings.localeCode`, so code
    /// outside a view's environment (error messages, alerts) follows the app's language rather
    /// than the system's, which `String(localized:)` would use.
    static var currentLocale: Locale {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }

    static func string(_ key: String) -> String {
        string(key, defaultValue: key, locale: currentLocale)
    }

    static func string(_ key: String, defaultValue: String, locale: Locale) -> String {
        guard let bundle = bundle(for: supportedResource(for: locale)) else { return defaultValue }
        return bundle.localizedString(forKey: key, value: defaultValue, table: nil)
    }

    /// Kept open: a bundle that is released after each lookup reads its strings from disk every time.
    private static func bundle(for resource: String) -> Bundle? {
        bundles.withLock { bundles in
            if let bundle = bundles[resource] { return bundle }
            guard let path = Bundle.main.path(forResource: resource, ofType: "lproj") else { return nil }
            let bundle = Bundle(path: path)
            bundles[resource] = bundle
            return bundle
        }
    }

    static func supportedResource(for locale: Locale) -> String {
        let identifier = locale.identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        if identifier.hasPrefix("zh-hant") || identifier.hasPrefix("zh-tw") || identifier.hasPrefix("zh-hk") || identifier.hasPrefix("zh-mo") {
            return "zh-Hant"
        }
        if identifier.hasPrefix("zh") { return "zh-Hans" }
        if identifier.hasPrefix("ja") { return "ja" }
        if identifier.hasPrefix("ko") { return "ko" }
        return "en"
    }
}
