import Foundation

@main struct CrashReportTests {
    @MainActor static func main() async throws {
        let privateText = "PRIVATE_selected_translation_email_activation_/Users/alice"
        let frame: [String: Any] = ["binaryName": "Aotia", "binaryUUID": "70B89F27-1634-3580-A695-57CDB41D7743", "offsetIntoBinaryTextSegment": 123, "address": 999, "reason": privateText]
        let tree = try JSONSerialization.data(withJSONObject: ["callStackTree": ["callStackPerThread": true, "callStacks": [["threadAttributed": true, "callStackRootFrames": [frame]], ["threadAttributed": false, "callStackRootFrames": [frame]]]], "reason": privateText])
        let report = CrashReport.sanitize(appVersion: "0.2.5", build: "10", osVersion: "macOS 27.0 (Build 26A123)", architecture: "arm64", exceptionType: 1, signal: 11, callStackJSON: tree)!
        let data = try report.encoded()
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        precondition(Set(json.keys) == Set(["v", "appVersion", "build", "osVersion", "architecture", "exceptionType", "signal", "frames"]), "Only approved anonymous fields may leave the device")
        precondition(!String(decoding: data, as: UTF8.self).contains(privateText), "Raw diagnostic text must never be uploaded")
        precondition(report.frames.count == 1 && report.osVersion == "27.0.0", "Only the attributed crashing stack is useful; OS build strings must be removed")
        precondition(CrashReport.sanitize(appVersion: privateText, build: "10", osVersion: "27.0", architecture: "arm64", exceptionType: 1, signal: 11, callStackJSON: tree) == nil, "Version fields cannot become a channel for private strings")
        let invalidFrames: [[String: Any]] = [
            ["binaryName": "/Users/alice/Aotia", "binaryUUID": frame["binaryUUID"]!, "offsetIntoBinaryTextSegment": 1],
            ["binaryName": "Aotia", "binaryUUID": privateText, "offsetIntoBinaryTextSegment": 1],
            ["binaryName": "Aotia", "binaryUUID": frame["binaryUUID"]!, "offsetIntoBinaryTextSegment": -1],
            ["binaryName": "Aotia", "binaryUUID": frame["binaryUUID"]!, "offsetIntoBinaryTextSegment": true],
            ["binaryName": "Aotia", "binaryUUID": frame["binaryUUID"]!, "offsetIntoBinaryTextSegment": 0.5],
            ["binaryName": "libswiftCore", "binaryUUID": frame["binaryUUID"]!, "offsetIntoBinaryTextSegment": 1]
        ]
        func sanitize(_ frames: [[String: Any]]) throws -> CrashReport? {
            let tree = try JSONSerialization.data(withJSONObject: ["callStacks": [["threadAttributed": true, "callStackRootFrames": frames]]])
            return CrashReport.sanitize(appVersion: "0.2.5", build: "10", osVersion: "27.0.0", architecture: "arm64", exceptionType: nil, signal: nil, callStackJSON: tree)
        }
        let filtered = try sanitize(invalidFrames)
        precondition(filtered?.frames.isEmpty == true, "Unknown modules, paths, non-UUIDs and invalid offsets must be excluded")
        let capped = try sanitize(Array(repeating: frame, count: 100))
        precondition(capped?.frames.count == 64, "A runaway stack must not create unbounded reports")
        let oversized = CrashReport.sanitize(appVersion: "0.2.5", build: "10", osVersion: "27.0", architecture: "arm64", exceptionType: nil, signal: nil, callStackJSON: Data(repeating: 32, count: 1_048_577))
        precondition(oversized == nil, "Raw input must be bounded before parsing")
        let deep = Data((String(repeating: "[", count: 150) + String(repeating: "]", count: 150)).utf8)
        precondition(CrashReport.sanitize(appVersion: "0.2.5", build: "10", osVersion: "27.0", architecture: "arm64", exceptionType: nil, signal: nil, callStackJSON: deep) == nil, "Deep diagnostics must not exhaust the parser stack")
        try await consentTests(report: report, privateText: privateText)
        print("Crash report tests passed: allowlist, stack bounds, consent epochs, off cancellation, HTTPS, queue limits/expiry/dedup and response handling")
    }
    @MainActor static func consentTests(report: CrashReport, privateText: String) async throws {
        let suite = "Aotia.CrashReportTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let storage = directory.appendingPathComponent("crash-reports.json")
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: directory) }
        var clock = Date()
        func reporter(endpoint: URL = URL(string: "https://example.invalid/diagnostics/crash")!) -> CrashReporter {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [CrashProtocol.self]
            return CrashReporter(defaults: defaults, storageURL: storage, endpoint: endpoint, configuration: config, now: { clock })
        }
        func settle() async { try? await Task.sleep(for: .milliseconds(60)) }
        func waitFor(_ condition: () -> Bool) async {
            for _ in 0..<100 { if condition() { return }; try? await Task.sleep(for: .milliseconds(10)) }
            precondition(condition(), "Network test timed out")
        }
        CrashProtocol.reset()
        let client = reporter()
        precondition(!client.isEnabled, "Anonymous reporting requires explicit opt-in")
        client.receive([report], since: clock, generation: client.generation)
        await settle()
        precondition(CrashProtocol.captured.isEmpty && client.pendingCount == 0, "No consent means no persistence or request")
        client.setEnabled(true)
        let firstGeneration = client.generation
        client.receive([report], since: clock.addingTimeInterval(-1), generation: firstGeneration)
        await settle()
        precondition(CrashProtocol.captured.isEmpty, "A delayed pre-consent MetricKit payload must be discarded")
        client.receive([report], since: clock, generation: firstGeneration)
        await waitFor { CrashProtocol.captured.count == 1 && client.pendingCount == 0 }
        let (request, body) = CrashProtocol.captured[0]
        precondition(body == (try? report.encoded()), "The actual HTTP body must contain exactly the sanitized DTO")
        precondition(request.httpShouldHandleCookies == false && request.value(forHTTPHeaderField: "Cache-Control") == "no-store", "Crash uploads must not attach account cookies or caches")
        let saved = try String(contentsOf: storage, encoding: .utf8)
        precondition(!saved.contains(privateText), "Local queue must not persist raw private diagnostics")
        client.receive([report], since: clock, generation: firstGeneration)
        await settle()
        precondition(CrashProtocol.captured.count == 1, "MetricKit redelivery must not duplicate recently accepted reports")
        client.setEnabled(false)
        precondition(!FileManager.default.fileExists(atPath: storage.path), "Opt-out purges report data")
        client.setEnabled(true)
        client.receive([report], since: clock, generation: firstGeneration)
        await settle()
        precondition(CrashProtocol.captured.count == 1, "A callback scheduled before off/on cannot adopt new consent")
        client.setEnabled(false)

        CrashProtocol.reset(hold: true)
        client.setEnabled(true)
        client.receive([report], since: clock, generation: client.generation)
        await waitFor { CrashProtocol.captured.count == 1 }
        client.setEnabled(false)
        await waitFor { CrashProtocol.stopped > 0 }
        await settle()
        precondition(client.pendingCount == 0 && CrashProtocol.captured.count == 1, "Disabling in-flight requests cancels them without retry or requeue")
        let restartedOff = reporter()
        await settle()
        precondition(!restartedOff.isEnabled && CrashProtocol.captured.count == 1, "Restarting while off cannot upload")

        CrashProtocol.reset(status: 503)
        client.setEnabled(true)
        client.receive([report], since: clock, generation: client.generation)
        await waitFor { CrashProtocol.captured.count == 1 }
        await settle()
        precondition(client.pendingCount == 1, "Temporary service failure keeps sanitized diagnostics for a bounded retry")
        let many = (1...15).map { index in CrashReport(v: 1, appVersion: report.appVersion, build: String(index), osVersion: report.osVersion, architecture: report.architecture, exceptionType: 1, signal: 11, frames: report.frames) }
        for item in many { client.receive([item], since: clock, generation: client.generation) }
        precondition(client.pendingCount == 10, "Offline storage must cap retained reports")
        clock = clock.addingTimeInterval(8 * 24 * 60 * 60)
        let expired = reporter()
        await settle()
        precondition(expired.pendingCount == 0 && CrashProtocol.captured.count == 1, "Expired queued reports must not upload on restart")
        expired.setEnabled(false)
        client.setEnabled(false)

        CrashProtocol.reset(status: 400)
        client.setEnabled(true)
        client.receive([report], since: clock, generation: client.generation)
        await waitFor { CrashProtocol.captured.count == 1 && client.pendingCount == 0 }
        client.setEnabled(false)
        let plaintext = reporter(endpoint: URL(string: "http://example.invalid/crash")!)
        plaintext.setEnabled(true)
        plaintext.receive([report], since: clock, generation: plaintext.generation)
        await settle()
        precondition(CrashProtocol.captured.count == 1, "Diagnostics must never be sent over plaintext HTTP")
        plaintext.setEnabled(false)
        for endpoint in ["https://example.invalid:444/crash", "https://example.invalid/crash?email=private", "https://example.invalid/crash#private", "https://user:password@example.invalid/crash"] {
            let unsafe = reporter(endpoint: URL(string: endpoint)!)
            unsafe.setEnabled(true)
            unsafe.receive([report], since: clock, generation: unsafe.generation)
            await settle()
            precondition(CrashProtocol.captured.count == 1, "Only a credential-free, query-free HTTPS endpoint on port 443 may receive diagnostics")
            unsafe.setEnabled(false)
        }
        CrashProtocol.reset()
        client.setEnabled(true)
        client.receive([report], since: clock, generation: client.generation)
        client.setEnabled(false)
        await settle()
        precondition(CrashProtocol.captured.isEmpty, "Withdrawing consent before the scheduled send must prevent its HTTP request")

        // Read-only parent directory models a real filesystem cleanup failure.
        client.setEnabled(true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("sanitized-fixture".utf8).write(to: storage)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        client.setEnabled(false)
        precondition(client.cleanupFailed && !client.isEnabled, "A failed purge must be visible while uploads remain disabled")
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let cleanupRetry = reporter()
        precondition(!cleanupRetry.cleanupFailed && !FileManager.default.fileExists(atPath: storage.path), "Restarting off retries previously failed local cleanup")
    }
}

private final class CrashProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var requests: [(URLRequest, Data)] = []
    nonisolated(unsafe) private static var status = 202
    nonisolated(unsafe) private static var hold = false
    nonisolated(unsafe) private static var stops = 0
    static func reset(status: Int = 202, hold: Bool = false) {
        lock.withLock { Self.requests = []; Self.status = status; Self.hold = hold; Self.stops = 0 }
    }
    static var captured: [(URLRequest, Data)] { lock.withLock { requests } }
    static var stopped: Int { lock.withLock { stops } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 1024)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        let (status, hold) = Self.lock.withLock { Self.requests.append((request, data)); return (Self.status, Self.hold) }
        if hold { return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: [:])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{\"accepted\":true}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { Self.lock.withLock { Self.stops += 1 } }
}
