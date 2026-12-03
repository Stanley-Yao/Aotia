import Foundation
import MetricKit

// A subscription belongs to one consent generation. Old callbacks cannot adopt a later opt-in.
final class MetricKitCrashSubscriber: NSObject, MXMetricManagerSubscriber, CrashReportSubscription, @unchecked Sendable {
    private let cancellationLock = NSLock()
    private var cancelled = false
    private let since: Date
    private let deliver: @Sendable ([CrashReport], Date) -> Void

    init(since: Date, deliver: @escaping @Sendable ([CrashReport], Date) -> Void) {
        self.since = since
        self.deliver = deliver
        super.init()
        MXMetricManager.shared.add(self)
    }

    func cancel() {
        cancellationLock.withLock {
            guard !cancelled else { return }
            cancelled = true
            // MetricKit removes asynchronously; calling remove from deinit can crash.
            // The owner cancels explicitly before releasing this subscriber.
            MXMetricManager.shared.remove(self)
        }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard cancellationLock.withLock({ !cancelled }) else { return }
        for payload in payloads.prefix(10) where payload.timeStampBegin >= since {
            let reports = (payload.crashDiagnostics ?? []).prefix(10).compactMap { crash in
                CrashReport.sanitize(appVersion: crash.applicationVersion,
                                     build: crash.metaData.applicationBuildVersion,
                                     osVersion: crash.metaData.osVersion,
                                     architecture: crash.metaData.platformArchitecture,
                                     exceptionType: crash.exceptionType, signal: crash.signal,
                                     callStackJSON: crash.callStackTree.jsonRepresentation())
            }
            if !reports.isEmpty, cancellationLock.withLock({ !cancelled }) { deliver(reports, payload.timeStampBegin) }
        }
    }
}

extension CrashReporter {
    func useMetricKit() {
        onConsentChange = { [weak self] enabled, generation, since in
            guard enabled, let since else { return nil }
            return MetricKitCrashSubscriber(since: since) { [weak self] reports, timestamp in
                Task { @MainActor in self?.receive(reports, since: timestamp, generation: generation) }
            }
        }
        startSubscription()
    }
}
