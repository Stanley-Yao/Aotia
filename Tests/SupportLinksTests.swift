import Foundation

@main
struct SupportLinksTests {
    static func main() {
        precondition(AppLocalization.codes.count == 33, "Adding web support must preserve all 33 interface languages")
        for language in AppLocalization.codes {
            let locale = ["zh-Hans", "zh-Hant"].contains(language) ? "zh" : "en"
            for (url, page) in [(SupportLinks.help(language: language), "help"), (SupportLinks.privacy(language: language), "privacy")] {
                precondition(url.absoluteString == "https://aotia.app/\(locale)/\(page)/", "Every interface language must open an existing public localized support page")
                precondition(url.scheme == "https" && url.host == "aotia.app" && url.user == nil && url.password == nil && url.query == nil && url.fragment == nil, "Support destinations must stay on the trusted HTTPS site without user data")
            }
        }
        for language in ["zh", "zh-TW", "zh_CN", "zh-Hant-HK"] {
            precondition(SupportLinks.help(language: language).absoluteString == "https://aotia.app/zh/help/", "Regional Chinese choices need the available Chinese support page")
        }
        for language in ["fr-CA", "unsupported", "../../other", "https://other.invalid"] {
            precondition(SupportLinks.privacy(language: language).absoluteString == "https://aotia.app/en/privacy/", "Unsupported web locales must use the English page rather than produce broken or arbitrary links")
        }
        let systemLocale = AppLocalization.resolvedCode("system").hasPrefix("zh") ? "zh" : "en"
        precondition(SupportLinks.help(language: "system").absoluteString == "https://aotia.app/\(systemLocale)/help/", "Follow system must resolve through the same language preference as the native interface")
        print("PASS: all 33 interface languages open exact trusted HTTPS help/privacy destinations with Chinese and English fallback")
    }
}
