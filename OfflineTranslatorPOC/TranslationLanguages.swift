import Foundation

struct TranslationLanguage: Identifiable, Equatable, Sendable {
    let code: String
    let name: String
    fileprivate let promptTargetName: String

    var id: String { code }
}

enum TranslationLanguages {
    static let automaticSource = TranslationLanguage(code: "auto", name: "自动检测", promptTargetName: "")

    static let targets = [
        TranslationLanguage(code: "en", name: "英语", promptTargetName: "英语"),
        TranslationLanguage(code: "zh-Hans", name: "简体中文", promptTargetName: "中文"),
        TranslationLanguage(code: "zh-Hant", name: "繁体中文", promptTargetName: "繁体中文"),
        TranslationLanguage(code: "ja", name: "日语", promptTargetName: "日语"),
        TranslationLanguage(code: "ko", name: "韩语", promptTargetName: "韩语"),
        TranslationLanguage(code: "fr", name: "法语", promptTargetName: "法语"),
        TranslationLanguage(code: "de", name: "德语", promptTargetName: "德语"),
        TranslationLanguage(code: "es", name: "西班牙语", promptTargetName: "西班牙语"),
        TranslationLanguage(code: "pt", name: "葡萄牙语", promptTargetName: "葡萄牙语"),
        TranslationLanguage(code: "tr", name: "土耳其语", promptTargetName: "土耳其语"),
        TranslationLanguage(code: "ru", name: "俄语", promptTargetName: "俄语"),
        TranslationLanguage(code: "ar", name: "阿拉伯语", promptTargetName: "阿拉伯语"),
        TranslationLanguage(code: "th", name: "泰语", promptTargetName: "泰语"),
        TranslationLanguage(code: "it", name: "意大利语", promptTargetName: "意大利语"),
        TranslationLanguage(code: "vi", name: "越南语", promptTargetName: "越南语"),
        TranslationLanguage(code: "ms", name: "马来语", promptTargetName: "马来语"),
        TranslationLanguage(code: "id", name: "印尼语", promptTargetName: "印尼语"),
        TranslationLanguage(code: "tl", name: "菲律宾语", promptTargetName: "菲律宾语"),
        TranslationLanguage(code: "hi", name: "印地语", promptTargetName: "印地语"),
        TranslationLanguage(code: "pl", name: "波兰语", promptTargetName: "波兰语"),
        TranslationLanguage(code: "cs", name: "捷克语", promptTargetName: "捷克语"),
        TranslationLanguage(code: "nl", name: "荷兰语", promptTargetName: "荷兰语"),
        TranslationLanguage(code: "km", name: "高棉语", promptTargetName: "高棉语"),
        TranslationLanguage(code: "my", name: "缅甸语", promptTargetName: "缅甸语"),
        TranslationLanguage(code: "fa", name: "波斯语", promptTargetName: "波斯语"),
        TranslationLanguage(code: "gu", name: "古吉拉特语", promptTargetName: "古吉拉特语"),
        TranslationLanguage(code: "ur", name: "乌尔都语", promptTargetName: "乌尔都语"),
        TranslationLanguage(code: "te", name: "泰卢固语", promptTargetName: "泰卢固语"),
        TranslationLanguage(code: "mr", name: "马拉地语", promptTargetName: "马拉地语"),
        TranslationLanguage(code: "he", name: "希伯来语", promptTargetName: "希伯来语"),
        TranslationLanguage(code: "bn", name: "孟加拉语", promptTargetName: "孟加拉语"),
        TranslationLanguage(code: "ta", name: "泰米尔语", promptTargetName: "泰米尔语"),
        TranslationLanguage(code: "uk", name: "乌克兰语", promptTargetName: "乌克兰语"),
    ]

    static func promptName(for code: String) -> String? {
        targets.first { $0.code == code }?.promptTargetName
    }
}
