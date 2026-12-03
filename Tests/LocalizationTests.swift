import Foundation

@main
struct LocalizationTests {
    static func main() {
        guard CommandLine.arguments.count == 2, let bundle = Bundle(path: CommandLine.arguments[1]) else {
            fatalError("Pass the built application bundle so localization tests check shipped resources")
        }
        precondition(AppLocalization.codes.count == 33 && Set(AppLocalization.codes).count == 33, "The interface picker must expose 33 distinct locales")
        precondition(!AppLocalization.codes.contains("system"), "Follow system is a preference, not an extra language")
        precondition(AppLocalization.resolvedCode("system", preferredLanguages: ["es-MX", "en-US"]) == "es", "Regional system languages must resolve to their translated UI")
        precondition(AppLocalization.resolvedCode("system", preferredLanguages: ["zh-TW"]) == "zh-Hant", "Traditional Chinese must not silently switch to simplified Chinese")
        precondition(AppLocalization.resolvedCode("system", preferredLanguages: ["unsupported"]) == "en", "Unsupported system languages need a predictable translated fallback")
        precondition(AppLocalization.isRightToLeft("ar") && AppLocalization.isRightToLeft("he") && !AppLocalization.isRightToLeft("en"), "Layout direction must follow the interface, not the translation target")
        for code in AppLocalization.codes {
            precondition(bundle.path(forResource: code, ofType: "lproj") != nil, "Every advertised interface language must ship a resource bundle: \(code)")
            let label = AppLocalization.text("界面语言", language: code, bundle: bundle)
            precondition(!label.isEmpty, "Every locale must have a usable language picker label")
            if code != "zh-Hans" && code != "zh-Hant" { precondition(label != "界面语言", "A selectable locale must not silently show the Chinese fallback: \(code)") }
        }
        precondition(AppLocalization.text("翻译", language: "en", bundle: bundle) == "Translate", "Explicit interface choice must override the system UI language")
        precondition(AppLocalization.text("翻译", language: "ja", bundle: bundle) != "Translate", "Language switching must look up the chosen resource rather than reuse a cached label")
        let failure = AppLocalization.render("运行失败：模型返回了空译文，未记录为成功翻译。", language: "en", bundle: bundle)
        precondition(!failure.contains("运行失败") && !failure.contains("模型返回"), "Existing status messages and app-owned error details must both change language")
        let completed = AppLocalization.render("完成 7 条测量。导出 JSON 可查看每条原文和译文。", language: "en", bundle: bundle)
        precondition(completed.contains("7") && !completed.contains("完成"), "Localized completion messages must preserve actual measurement counts")
        let provenance = AppLocalization.render("Preview · 系统选区", language: "en", bundle: bundle)
        precondition(provenance.contains("Preview") && !provenance.contains("系统选区"), "Capture provenance must retain the source app name while translating the UI text")
        print("PASS: 33 shipped UI locales, regional/system fallback, script distinction, RTL layout, immediate lookup, status arguments and provenance")
    }
}
