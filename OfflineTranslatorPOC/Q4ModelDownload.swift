import Foundation
import CryptoKit

// Pinned to the official Tencent revision already verified by the runtime.
enum Q4ModelDownload {
    static let filename = "Hy-MT2-1.8B-Q4_K_M.gguf"
    static let bytes: Int64 = 1_133_080_448
    static let sha = "dc5f44fcf1fa496ee7ad725982c0c8c553a4de00259b53af84c4b89fb0c06699"
    static let url = URL(string: "https://huggingface.co/tencent/Hy-MT2-1.8B-GGUF/resolve/a0c709d9fac510f2c807aa3af52872340dc37a4a/Hy-MT2-1.8B-Q4_K_M.gguf?download=true")!

    static func download(into directory: URL, sourceURL: URL = url, expectedBytes: Int64 = bytes, expectedSHA: String = sha, progress: @escaping @Sendable (Int64) -> Void, verifying: @escaping @Sendable () -> Void) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 3600
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (temporary, response) = try await session.download(from: sourceURL, delegate: ModelDownloadProgress(progress: progress))
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw failure("模型下载失败，请检查网络后重试。")
        }
        try Task.checkCancellation()
        verifying()
        let verification = Task.detached { try install(temporary, into: directory, expectedBytes: expectedBytes, expectedSHA: expectedSHA) }
        try await withTaskCancellationHandler { try await verification.value } onCancel: { verification.cancel() }
    }

    static func install(_ source: URL, into directory: URL, expectedBytes: Int64 = bytes, expectedSHA: String = sha) throws {
        let fm = FileManager.default
        let properties = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard properties.isRegularFile == true, properties.isSymbolicLink != true, Int64(properties.fileSize ?? 0) == expectedBytes else {
            throw failure("模型文件大小不正确，请重新下载。")
        }
        let file = try FileHandle(forReadingFrom: source)
        defer { try? file.close() }
        var checksum = SHA256()
        while let chunk = try file.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            checksum.update(data: chunk)
        }
        guard checksum.finalize().map({ String(format: "%02x", $0) }).joined() == expectedSHA else {
            throw failure("模型校验失败，请重新下载。")
        }
        try Task.checkCancellation()
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(filename)
        guard !fm.fileExists(atPath: destination.path) else { throw failure("本地存在同名模型，请移走后重试下载。") }
        // Stage on the destination volume so a partial copy is never listed as GGUF.
        let staging = directory.appendingPathComponent(UUID().uuidString + ".downloading")
        defer { try? fm.removeItem(at: staging) }
        try fm.copyItem(at: source, to: staging)
        try Task.checkCancellation()
        try fm.moveItem(at: staging, to: destination)
    }

    static func failure(_ message: String) -> NSError {
        NSError(domain: "Q4ModelDownload", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

private final class ModelDownloadProgress: NSObject, URLSessionDownloadDelegate, Sendable {
    let progress: @Sendable (Int64) -> Void
    init(progress: @escaping @Sendable (Int64) -> Void) { self.progress = progress }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) { progress(totalBytesWritten) }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
