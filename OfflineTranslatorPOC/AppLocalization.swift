import Foundation

// UI language is independent from the source and target of a translation request.
enum AppLocalization {
    static let codes = TranslationLanguages.targets.map { $0.code == "tl" ? "fil" : $0.code }

    static var systemLanguages: [String] {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String] ?? Locale.preferredLanguages
    }

    static func resolvedCode(_ choice: String, preferredLanguages: [String] = systemLanguages) -> String {
        let candidates = choice == "system" ? preferredLanguages : [choice]
        for candidate in candidates {
            if codes.contains(candidate) { return candidate }
            let language = Locale.Language(identifier: candidate)
            let code = language.languageCode?.identifier ?? ""
            if code == "zh" { return language.script?.identifier == "Hant" ? "zh-Hant" : "zh-Hans" }
            if code == "tl" { return "fil" }
            if codes.contains(code) { return code }
        }
        return "en"
    }

    static func locale(_ choice: String) -> Locale { Locale(identifier: resolvedCode(choice)) }
    static func isRightToLeft(_ choice: String) -> Bool { ["ar", "fa", "he", "ur"].contains(resolvedCode(choice)) }
    static func nativeName(_ code: String) -> String { Locale(identifier: code).localizedString(forIdentifier: code) ?? code }
    static func languageName(_ code: String, interface: String) -> String {
        locale(interface).localizedString(forIdentifier: code == "tl" ? "fil" : code) ?? code
    }

    static func text(_ key: String, language: String? = nil, bundle: Bundle = .main) -> String {
        let choice = language ?? UserDefaults.standard.string(forKey: "interfaceLanguage") ?? "zh-Hans"
        let code = resolvedCode(choice)
        guard let path = bundle.path(forResource: code, ofType: "lproj"), let localized = Bundle(path: path) else { return key }
        return localized.localizedString(forKey: key, value: key, table: "Localizable")
    }

    static func format(_ key: String, language: String? = nil, _ arguments: CVarArg...) -> String {
        String(format: text(key, language: language), locale: locale(language ?? UserDefaults.standard.string(forKey: "interfaceLanguage") ?? "zh-Hans"), arguments: arguments)
    }

    // Stored status strings retain their original text so changing the UI language
    // also updates messages that were already visible, without clearing results.
    static func render(_ message: String, language: String? = nil, bundle: Bundle = .main) -> String {
        let direct = text(message, language: language, bundle: bundle)
        if direct != message { return direct }
        for prefix in ["运行失败：", "导出失败：", "编码失败：", "无法更改登录启动："] where message.hasPrefix(prefix) {
            let detail = String(message.dropFirst(prefix.count))
            return String(format: text(prefix + "%@", language: language, bundle: bundle), render(detail, language: language, bundle: bundle))
        }
        let patterns: [(String, String, Bool)] = [
            ("^完成 ([0-9]+) 条测量。导出 JSON 可查看每条原文和译文。$", "完成 %ld 条测量。导出 JSON 可查看每条原文和译文。", true),
            ("^无法监听快捷键（(-?[0-9]+)）。$", "无法监听快捷键（%ld）。", true),
            ("^快捷键可能被其他应用占用（(-?[0-9]+)），请换一个。$", "快捷键可能被其他应用占用（%ld），请换一个。", true),
            ("^本机推理服务返回 HTTP ([0-9]+)，未生成成功报告。$", "本机推理服务返回 HTTP %ld，未生成成功报告。", true),
            ("^(.*) · 系统选区$", "%@ · 系统选区", false),
            ("^(.*) · 自动复制选区（已更新剪贴板）$", "%@ · 自动复制选区（已更新剪贴板）", false),
        ]
        for (pattern, key, numeric) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
                  let range = Range(match.range(at: 1), in: message) else { continue }
            let argument = String(message[range])
            let translated = text(key, language: language, bundle: bundle)
            return numeric ? String(format: translated, Int(argument) ?? 0) : String(format: translated, argument)
        }
        return message
    }
}
