import Foundation

@MainActor
final class TestEngine: TranslationEngine {
    let name = "Test"
    var prepared = false
    var onTranslate: (() -> Void)?
    var shouldFailPreparation = false
    var shouldFail = false
    var shouldReturnEmpty = false
    func prepare() async throws {
        try await Task.sleep(for: .milliseconds(80))
        if shouldFailPreparation { throw NSError(domain: "PreparationFailure", code: 1) }
        prepared = true
    }
    func translate(_ text: String) async throws -> String {
        precondition(prepared, "Preparation must precede measurement")
        onTranslate?()
        if shouldFail { throw NSError(domain: "TranslationFailure", code: 1) }
        try await Task.sleep(for: .milliseconds(2))
        return shouldReturnEmpty ? "" : "translated: \(text)"
    }
}

@main
struct BenchmarkTests {
    @MainActor static func main() async throws {
        let engine = TestEngine()
        let report = try await BenchmarkRunner().run(engine: engine, source: "en", target: "zh-Hans", texts: ["hello", "long input"], repetitions: 2)
        precondition(report.samples.count == 5, "First request plus two passes of each input are required")
        precondition(report.samples.map(\.phase) == ["session-first", "warm-1", "warm-1", "warm-2", "warm-2"], "First request must not pollute warm samples")
        precondition(report.samples.map(\.source) == ["hello", "hello", "long input", "hello", "long input"], "Both input lengths must be measured on every pass")
        precondition(report.preparationMilliseconds >= 70, "Preparation/download must have a separate timing")
        precondition(report.samples[0].milliseconds < report.preparationMilliseconds, "Translation timing must exclude preparation")
        precondition(report.samples[0].translation == "translated: hello", "Reports must carry actual engine results")
        let decoded = try JSONDecoder().decode(BenchmarkReport.self, from: JSONEncoder().encode(report))
        precondition(decoded.samples.count == 5, "Saved benchmark must preserve measurements")
        let single = try await BenchmarkRunner().run(engine: engine, source: "en", target: "zh-Hans", texts: ["hello"], repetitions: 0)
        precondition(single.samples.count == 1, "Manual translation must not issue duplicate requests")
        var preparedNotice = false
        engine.onTranslate = { precondition(preparedNotice, "The UI must leave preparation before inference starts") }
        _ = try await BenchmarkRunner().run(engine: engine, source: "en", target: "zh-Hans", texts: ["hello"], repetitions: 0, onPrepared: {
            precondition(engine.prepared, "The UI must not claim readiness before preparation finishes")
            preparedNotice = true
        })
        engine.onTranslate = nil
        engine.shouldFailPreparation = true
        do {
            _ = try await BenchmarkRunner().run(engine: engine, source: "en", target: "zh-Hans", texts: ["hello"], repetitions: 0, onPrepared: {
                fatalError("Failed preparation must not advance the loading UI to inference")
            })
            fatalError("Preparation failure must propagate")
        } catch { precondition((error as NSError).domain == "PreparationFailure") }
        engine.shouldFailPreparation = false
        engine.shouldFail = true
        do {
            _ = try await BenchmarkRunner().run(engine: engine, source: "en", target: "zh-Hans", texts: ["hello"], repetitions: 1)
            fatalError("Failed translation must never produce a successful report")
        } catch { precondition((error as NSError).domain == "TranslationFailure") }
        engine.shouldFail = false
        engine.shouldReturnEmpty = true
        do {
            _ = try await BenchmarkRunner().run(engine: engine, source: "en", target: "zh-Hans", texts: ["hello"], repetitions: 0)
            fatalError("Empty engine output must never count as a successful translation")
        } catch { precondition(error is BenchmarkError) }
        do {
            _ = try await BenchmarkRunner().run(engine: engine, source: "en", target: "zh-Hans", texts: ["hello"], repetitions: -1)
            fatalError("Negative repetitions must be rejected")
        } catch { precondition(error is BenchmarkError) }
        for texts in [[], ["   "]] as [[String]] {
            do {
                _ = try await BenchmarkRunner().run(engine: engine, source: "en", target: "zh-Hans", texts: texts, repetitions: 1)
                fatalError("Empty inputs must be rejected before starting a benchmark")
            } catch { precondition((error as NSError).domain != "TranslationFailure") }
        }
        print("PASS: benchmark isolation, first/warm labeling, both input lengths, real output, JSON round-trip, single request, failure propagation, empty-output rejection, input validation, preparation-stage notification")
    }
}
