import Foundation
import Combine

protocol CrashReportSubscription: AnyObject { func cancel() }

@MainActor
final class CrashReporter: ObservableObject {
    static let preferenceKey = "anonymousCrashReportsEnabled"
    static let endpoint = URL(string: "https://cew8l7cp7d.execute-api.us-west-2.amazonaws.com/diagnostics/crash")!
    private static let consentDateKey = "anonymousCrashReportsConsentSince"
    private static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    @Published private(set) var isEnabled: Bool
    @Published private(set) var cleanupFailed = false
    private(set) var generation: UInt64 = 0
    private(set) var consentSince: Date?
    private let defaults: UserDefaults
    private let storageURL: URL
    private let endpoint: URL
    private let session: URLSession
    private let now: () -> Date
    private var state = State()
    private var uploadTask: Task<Void, Never>?
    private var subscription: CrashReportSubscription?
    var onConsentChange: ((Bool, UInt64, Date?) -> CrashReportSubscription?)?

    private struct Entry: Codable { let report: CrashReport; let created: Date }
    private struct Sent: Codable { let fingerprint: String; let created: Date }
    private struct State: Codable { var pending: [Entry] = []; var sent: [Sent] = [] }
    var pendingCount: Int { state.pending.count }

    init(defaults: UserDefaults = .standard, storageURL: URL? = nil, endpoint: URL = CrashReporter.endpoint,
         configuration: URLSessionConfiguration = .ephemeral, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.storageURL = storageURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Aotia/crash-reports.json")
        self.endpoint = endpoint
        self.now = now
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.httpAdditionalHeaders = ["User-Agent": "Aotia-Crash-Reporter", "Accept-Language": "en"]
        session = URLSession(configuration: configuration, delegate: CrashReportRedirectBlocker(), delegateQueue: nil)
        isEnabled = defaults.bool(forKey: Self.preferenceKey)
        consentSince = defaults.object(forKey: Self.consentDateKey) as? Date
        if isEnabled {
            if consentSince == nil { consentSince = now(); defaults.set(consentSince, forKey: Self.consentDateKey) }
            if let size = try? self.storageURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
               size <= 262_144, let data = try? Data(contentsOf: self.storageURL),
               let saved = try? JSONDecoder().decode(State.self, from: data) { state = saved }
            prune()
            persist()
            flush()
        } else { purge() }
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        generation &+= 1
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.preferenceKey)
        uploadTask?.cancel()
        uploadTask = nil
        subscription?.cancel()
        subscription = nil
        if enabled {
            consentSince = now()
            defaults.set(consentSince, forKey: Self.consentDateKey)
        } else {
            consentSince = nil
            defaults.removeObject(forKey: Self.consentDateKey)
            purge()
        }
        subscription = onConsentChange?(enabled, generation, consentSince)
        if enabled { flush() }
    }

    func startSubscription() {
        subscription?.cancel()
        subscription = onConsentChange?(isEnabled, generation, consentSince)
    }

    func receive(_ reports: [CrashReport], since: Date, generation capturedGeneration: UInt64) {
        guard isEnabled, generation == capturedGeneration, let consentSince, since >= consentSince else { return }
        prune()
        for report in reports.prefix(10) where report.isValid {
            let fingerprint = report.fingerprint
            guard !state.pending.contains(where: { $0.report.fingerprint == fingerprint }),
                  !state.sent.contains(where: { $0.fingerprint == fingerprint }) else { continue }
            state.pending.append(Entry(report: report, created: now()))
        }
        state.pending = Array(state.pending.suffix(10))
        persist()
        flush()
    }

    func flush() {
        guard isEnabled, uploadTask == nil, !state.pending.isEmpty,
              endpoint.scheme == "https", endpoint.host?.isEmpty == false, endpoint.user == nil, endpoint.password == nil,
              endpoint.query == nil, endpoint.fragment == nil, endpoint.port == nil || endpoint.port == 443 else { return }
        let capturedGeneration = generation
        uploadTask = Task { [weak self] in
            guard let self else { return }
            await self.sendPending(generation: capturedGeneration)
            guard self.generation == capturedGeneration else { return }
            self.uploadTask = nil
        }
    }

    private func sendPending(generation capturedGeneration: UInt64) async {
        while isEnabled && generation == capturedGeneration && !Task.isCancelled {
            prune()
            persist()
            guard let entry = state.pending.first, let data = try? entry.report.encoded() else { return }
            var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpMethod = "POST"
            request.httpShouldHandleCookies = false
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
            request.httpBody = data
            guard isEnabled, generation == capturedGeneration, !Task.isCancelled else { return }
            var shouldRetry = true
            do {
                let (_, response) = try await session.data(for: request)
                guard isEnabled, generation == capturedGeneration, !Task.isCancelled else { return }
                if let response = response as? HTTPURLResponse, response.url == endpoint {
                    if response.statusCode == 202 {
                        state.sent.append(Sent(fingerprint: entry.report.fingerprint, created: now()))
                        shouldRetry = false
                    } else if (400...499).contains(response.statusCode) && response.statusCode != 429 {
                        shouldRetry = false
                    }
                }
            } catch {
                guard isEnabled, generation == capturedGeneration, !Task.isCancelled else { return }
            }
            if shouldRetry {
                do { try await Task.sleep(for: .seconds(300)) } catch { return }
            } else {
                state.pending.removeAll { $0.report.fingerprint == entry.report.fingerprint }
                prune()
                persist()
            }
        }
    }

    private func prune() {
        let cutoff = now().addingTimeInterval(-Self.lifetime)
        state.pending = Array(state.pending.filter { $0.created >= cutoff && $0.created >= (consentSince ?? now()) && $0.created <= now() && $0.report.isValid }.suffix(10))
        state.sent = Array(state.sent.filter { $0.created >= cutoff && $0.created <= now() && $0.fingerprint.count == 64 }.suffix(40))
    }

    private func persist() {
        guard isEnabled, let data = try? JSONEncoder().encode(state) else { return }
        do {
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: storageURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
        } catch { /* Reporting is best effort; do not log payloads or paths. */ }
    }

    private func purge() {
        state = State()
        cleanupFailed = false
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
        do { try FileManager.default.removeItem(at: storageURL) }
        catch { cleanupFailed = true }
    }
}

private final class CrashReportRedirectBlocker: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
