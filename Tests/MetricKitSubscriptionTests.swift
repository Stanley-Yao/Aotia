import Foundation

// Exercise the real asynchronous MetricKit registry: opt-out must unregister while
// the subscriber is alive, and releasing it must never schedule another removal.
@main struct MetricKitSubscriptionTests {
    @MainActor static func main() async throws {
        for _ in 0..<50 {
            autoreleasepool {
                let subscriber = MetricKitCrashSubscriber(since: Date()) { _, _ in }
                DispatchQueue.concurrentPerform(iterations: 4) { _ in subscriber.cancel() }
                subscriber.cancel()
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(200))
        print("PASS: 50 real MetricKit register/repeated-cancel/release cycles survive asynchronous removal")
    }
}
