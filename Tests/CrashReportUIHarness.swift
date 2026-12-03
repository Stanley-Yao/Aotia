import SwiftUI
import AppKit

// Interactive test app: isolated preferences and storage; no AppServices or MetricKit subscription.
@main struct CrashReportUIHarness: App {
    @StateObject private var reporter: CrashReporter
    @State private var language = "en"
    @State private var result = "No synthetic report sent."

    init() {
        let suite = "Aotia.CrashUIHarness." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HarnessProtocol.self]
        _reporter = StateObject(wrappedValue: CrashReporter(defaults: defaults, storageURL: directory.appendingPathComponent("queue.json"), configuration: config))
    }

    var body: some Scene {
        WindowGroup("Aotia — isolated crash consent test") {
            Form {
                Picker("Test language", selection: $language) {
                    Text("English").tag("en")
                    Text("简体中文").tag("zh-Hans")
                }
                CrashReportSettingsSection(reporter: reporter, language: language)
                Section("Test harness only") {
                    Text("Uses temporary preferences and storage. Does not subscribe to MetricKit or crash the app. Synthetic version 999.0.0 identifies this test in the collector.")
                        .font(.caption)
                    Button("Send synthetic report") {
                        let fixture = CrashReport(v: 1, appVersion: "999.0.0", build: "99999999", osVersion: "27.0.0", architecture: "arm64", exceptionType: 1, signal: 11,
                                                  frames: [.init(binaryUUID: "70b89f27-1634-3580-a695-57cdb41d7743", offset: 123, module: "app")])
                        reporter.receive([fixture], since: Date(), generation: reporter.generation)
                        result = reporter.isEnabled ? "Synthetic report queued; awaiting HTTP response." : "Consent is off: no request or queued report."
                    }
                    Text(result).font(.caption).textSelection(.enabled)
                    Text("Endpoint: \(CrashReporter.endpoint.absoluteString)").font(.caption).textSelection(.enabled)
                }
            }
            .formStyle(.grouped)
            .frame(width: 600, height: 540)
            .task {
                while !Task.isCancelled {
                    if let status = HarnessProtocol.responseStatus { result = "Synthetic collector response: HTTP \(status)." }
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
        }
    }
}

private final class HarnessProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var status: Int?
    static var responseStatus: Int? { lock.withLock { status } }
    private var forwardingTask: URLSessionDataTask?
    private var forwardingSession: URLSession?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var forwarded = request
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var data = Data()
            var bytes = [UInt8](repeating: 0, count: 1024)
            while true {
                let count = stream.read(&bytes, maxLength: bytes.count)
                if count <= 0 { break }
                data.append(contentsOf: bytes.prefix(count))
            }
            forwarded.httpBody = data
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.protocolClasses = []
        let session = URLSession(configuration: config, delegate: HarnessRedirectBlocker(), delegateQueue: nil)
        forwardingSession = session
        forwardingTask = session.dataTask(with: forwarded) { [weak self] data, response, error in
            guard let self else { return }
            if let error { self.client?.urlProtocol(self, didFailWithError: error); return }
            if let response {
                Self.lock.withLock { Self.status = (response as? HTTPURLResponse)?.statusCode }
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            if let data { self.client?.urlProtocol(self, didLoad: data) }
            self.client?.urlProtocolDidFinishLoading(self)
            session.finishTasksAndInvalidate()
        }
        forwardingTask?.resume()
    }
    override func stopLoading() { forwardingTask?.cancel(); forwardingSession?.invalidateAndCancel() }
}

private final class HarnessRedirectBlocker: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
}
