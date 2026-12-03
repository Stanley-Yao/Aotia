import Foundation
import CryptoKit

@main
struct Q4ModelDownloadTests {
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let staged = root.appendingPathComponent("download.tmp")
        let models = root.appendingPathComponent("models")
        let bytes = Data([0x47, 0x47, 0x55, 0x46, 3, 0, 0, 0] + Array(repeating: UInt8(8), count: 24))
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        try bytes.write(to: staged)
        do { try Q4ModelDownload.install(staged, into: models, expectedBytes: 1, expectedSHA: digest); fatalError("Truncated downloads must never become selectable models") } catch {}
        precondition(!fm.fileExists(atPath: models.appendingPathComponent(Q4ModelDownload.filename).path))
        do { try Q4ModelDownload.install(staged, into: models, expectedBytes: Int64(bytes.count), expectedSHA: String(repeating: "0", count: 64)); fatalError("Changed/corrupt weights must not be installed") } catch {}
        try Q4ModelDownload.install(staged, into: models, expectedBytes: Int64(bytes.count), expectedSHA: digest)
        let installed = models.appendingPathComponent(Q4ModelDownload.filename)
        let installedData = try Data(contentsOf: installed)
        precondition(installedData == bytes, "Verified bytes must reach the runtime's exact filename")
        try bytes.write(to: staged)
        do { try Q4ModelDownload.install(staged, into: models, expectedBytes: Int64(bytes.count), expectedSHA: digest); fatalError("A download must never silently overwrite existing user weights") } catch {}
        let preservedData = try Data(contentsOf: installed)
        precondition(preservedData == bytes, "Failed installation must preserve an existing model")
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try Q4ModelDownload.install(staged, into: root.appendingPathComponent("cancelled"), expectedBytes: Int64(bytes.count), expectedSHA: digest)
        }
        do { try await cancelled.value; fatalError("Cancelled verification must never publish a selectable model") } catch is CancellationError {}
        precondition(!fm.fileExists(atPath: root.appendingPathComponent("cancelled").path))
        let files = try fm.contentsOfDirectory(atPath: models.path)
        precondition(files.allSatisfy { !$0.hasSuffix(".downloading") })
        if let base = CommandLine.arguments.dropFirst().first {
            let downloaded = root.appendingPathComponent("network")
            try await Q4ModelDownload.download(into: downloaded, sourceURL: URL(string: base + "/ok")!, expectedBytes: Int64(bytes.count), expectedSHA: digest, progress: { _ in }, verifying: {})
            let networkBytes = try Data(contentsOf: downloaded.appendingPathComponent(Q4ModelDownload.filename))
            precondition(networkBytes == bytes, "The real URLSession path must install the exact verified response")
            do {
                try await Q4ModelDownload.download(into: root.appendingPathComponent("http-failure"), sourceURL: URL(string: base + "/fail")!, expectedBytes: Int64(bytes.count), expectedSHA: digest, progress: { _ in }, verifying: {})
                fatalError("HTTP failures must not install a model")
            } catch {}
            let downloading = Task {
                try await Q4ModelDownload.download(into: root.appendingPathComponent("network-cancel"), sourceURL: URL(string: base + "/slow")!, expectedBytes: Int64(bytes.count), expectedSHA: digest, progress: { _ in }, verifying: {})
            }
            try await Task.sleep(for: .milliseconds(100))
            downloading.cancel()
            do { try await downloading.value; fatalError("Cancelling a live network task must stop installation") }
            catch is CancellationError {} catch let error as URLError where error.code == .cancelled {}
            precondition(!fm.fileExists(atPath: root.appendingPathComponent("network-cancel").path))
        }
        print("PASS: reject truncation and checksum failures, install verified weights only, preserve existing models")
    }
}
