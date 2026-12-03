import Foundation

@MainActor
protocol TranslationEngine {
    var name: String { get }
    var provenance: [String: String]? { get }
    func prepare() async throws
    func translate(_ text: String) async throws -> String
}

extension TranslationEngine {
    var provenance: [String: String]? { nil }
}

struct BenchmarkSample: Codable, Identifiable {
    var id: Int
    var phase: String
    var source: String
    var translation: String
    var milliseconds: Double
    var residentBytes: UInt64?
}

struct BenchmarkReport: Codable {
    var engine: String
    var sourceLanguage: String
    var targetLanguage: String
    var createdAt: Date
    var preparationMilliseconds: Double
    var samples: [BenchmarkSample]
    var provenance: [String: String]? = nil
}
