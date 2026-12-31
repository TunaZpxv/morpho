import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case tr = "tr"
    case en = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tr: return "Türkçe"
        case .en: return "English"
        }
    }

    func t(_ tr: String, _ en: String) -> String {
        self == .tr ? tr : en
    }

    static var systemDefault: AppLanguage {
        Locale.preferredLanguages.first?.hasPrefix("tr") == true ? .tr : .en
    }
}
