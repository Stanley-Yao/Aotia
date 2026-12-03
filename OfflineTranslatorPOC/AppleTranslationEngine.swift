import Foundation
@preconcurrency import Translation

@MainActor
final class AppleTranslationEngine: TranslationEngine {
    let name = "Apple Translation"
    private let session: TranslationSession

    init(session: TranslationSession) { self.session = session }
    func prepare() async throws {
        // Automatic source detection needs the text supplied to translate(_:).
        guard session.sourceLanguage != nil else { return }
        try await session.prepareTranslation()
    }
    func translate(_ text: String) async throws -> String {
        try await session.translate(text).targetText
    }
}
