import SwiftUI
import Darwin
import MetricKit

// Deliberately crashing this separate test app never touches Aotia preferences or license storage.
@main struct CrashCaptureHarness: App {
    @StateObject private var reporter: CrashReporter
    @State private var status = "Waiting for an OS-generated MetricKit report."
    private let queue = FileManager.default.temporaryDirectory.appendingPathComponent("AotiaCrashCaptureHarness/queue.json")
    init() {
        let defaults = UserDefaults.standard
        let queue = FileManager.default.temporaryDirectory.appendingPathComponent("AotiaCrashCaptureHarness/queue.json")
        let value = CrashReporter(defaults: defaults, storageURL: queue)
        value.useMetricKit()
        _reporter = StateObject(wrappedValue: value)
    }
    var body: some Scene {
        WindowGroup("Aotia — isolated MetricKit crash capture test") {
            VStack(alignment: .leading, spacing: 18) {
                Text("Isolated MetricKit capture test").font(.title2.bold())
                Text("Separate bundle and preferences. No license or translation data. Build 99999998 identifies an actual OS crash from this test app.")
                Toggle("Enable anonymous reports for this test app", isOn: Binding(get: { reporter.isEnabled }, set: { reporter.setEnabled($0) }))
                Button("Crash this isolated test app") { abort() }.disabled(!reporter.isEnabled)
                Text(status).font(.caption).textSelection(.enabled)
                Text("Only MetricKit supplies reports here; no synthetic reports are injected.").font(.caption)
            }.padding(24).frame(width: 560)
            .task {
                let payloads = MXMetricManager.shared.pastDiagnosticPayloads
                let safeMetadata: [[String: Any]] = payloads.prefix(10).map { payload in
                    ["windowAfterConsent": payload.timeStampBegin >= (reporter.consentSince ?? .distantFuture),
                     "crashes": (payload.crashDiagnostics ?? []).prefix(10).map { crash in
                        ["appVersion": crash.applicationVersion, "build": crash.metaData.applicationBuildVersion,
                         "osVersion": crash.metaData.osVersion, "architecture": crash.metaData.platformArchitecture]
                     }]
                }
                if let data = try? JSONSerialization.data(withJSONObject: safeMetadata) {
                    try? data.write(to: queue.deletingLastPathComponent().appendingPathComponent("metric-metadata.json"), options: .atomic)
                }
                while !Task.isCancelled {
                    if let data = try? Data(contentsOf: queue), let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        let sent = (state["sent"] as? [Any])?.count ?? 0
                        let pending = (state["pending"] as? [Any])?.count ?? 0
                        if sent > 0 { status = "OS-generated report accepted by collector (HTTP 202)." }
                        else if pending > 0 { status = "OS-generated report sanitized and queued." }
                    }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }.windowResizability(.contentSize)
    }
}
