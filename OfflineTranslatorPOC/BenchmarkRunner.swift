import Foundation
import Darwin

@MainActor
struct BenchmarkRunner {
    static func texts(for source: String) -> [String] {
        source == "en" ? [
            "Where is the nearest train station?",
            "I am visiting this city for the first time. Tomorrow morning I need to take a train to the airport, but I do not know which station to use. Could you please explain the route, tell me how long the journey takes, and let me know whether I should buy my ticket in advance?"
        ] : [
            "最近的火车站在哪里？",
            "这是我第一次来到这座城市。明天早上我需要乘火车去机场，但我不知道应该去哪个车站。请告诉我具体路线、整个行程需要多长时间，以及是否需要提前购买车票。我的行李比较多，所以希望尽量减少换乘。"
        ]
    }

    func run(engine: any TranslationEngine, source: String, target: String, texts: [String], repetitions: Int, onPrepared: () -> Void = {}) async throws -> BenchmarkReport {
        guard !texts.isEmpty, texts.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }), repetitions >= 0 else {
            throw BenchmarkError.invalidInput
        }
        let clock = ContinuousClock()
        let preparationStart = clock.now
        try await engine.prepare()
        let preparation = milliseconds(preparationStart.duration(to: clock.now))
        onPrepared()
        var samples: [BenchmarkSample] = []
        func measure(_ text: String, phase: String) async throws {
            try Task.checkCancellation()
            let start = clock.now
            let output = try await engine.translate(text)
            let elapsed = milliseconds(start.duration(to: clock.now))
            guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw BenchmarkError.emptyTranslation }
            samples.append(BenchmarkSample(id: samples.count, phase: phase, source: text, translation: output, milliseconds: elapsed, residentBytes: residentMemory()))
        }
        try await measure(texts[0], phase: "session-first")
        for repetition in 0..<repetitions {
            for text in texts { try await measure(text, phase: "warm-\(repetition + 1)") }
        }
        return BenchmarkReport(engine: engine.name, sourceLanguage: source, targetLanguage: target, createdAt: Date(), preparationMilliseconds: preparation, samples: samples, provenance: engine.provenance)
    }

    private func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    private func residentMemory() -> UInt64? {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? UInt64(info.resident_size) : nil
    }
}

enum BenchmarkError: LocalizedError {
    case invalidInput, emptyTranslation
    var errorDescription: String? {
        switch self {
        case .invalidInput: "请输入非空文本，并至少运行一次。"
        case .emptyTranslation: "引擎返回了空译文，未生成成功报告。"
        }
    }
}
