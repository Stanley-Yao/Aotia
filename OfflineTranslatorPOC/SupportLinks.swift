import Foundation

struct SupportLinks {
    static func help(language: String) -> URL {
        URL(string: "https://aotia.app/\(websiteLanguage(language))/help/")!
    }

    static func privacy(language: String) -> URL {
        URL(string: "https://aotia.app/\(websiteLanguage(language))/privacy/")!
    }

    private static func websiteLanguage(_ language: String) -> String {
        AppLocalization.resolvedCode(language).hasPrefix("zh") ? "zh" : "en"
    }
}
