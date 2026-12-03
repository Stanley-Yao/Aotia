import Foundation
import CryptoKit
import Darwin
import AppKit
import Security

struct NativeRuntimeProfile: Sendable {
    let alias: String
    let filename: String
    let bytes: Int64
    let sha: String
    let officialSHA: String

    static let light = NativeRuntimeProfile(alias: "hy-mt2-1.8b-1.25bit", filename: "Hy-MT2-1.8B-1.25Bit-STQ43.gguf", bytes: 461_860_800,
        sha: "e482a38ceaaf8420573483c96ddc8449922b5f5de6a8023b70316e65d41e6de7",
        officialSHA: "cc497fe8f033b52b3b8b00a7669e9661435432f9d4cd43f7ed24400c01507a93")
    static let q4 = NativeRuntimeProfile(alias: "hy-mt2-1.8b-q4", filename: Q4ModelDownload.filename,
        bytes: Q4ModelDownload.bytes, sha: Q4ModelDownload.sha, officialSHA: Q4ModelDownload.sha)

    func validate(_ url: URL) throws {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG else {
            throw NativeModelRuntime.failure("Selected model is missing or failed checksum verification")
        }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              Int64(values.fileSize ?? 0) == bytes, try Self.digest(url) == sha else {
            throw NativeModelRuntime.failure("Selected model is missing or failed checksum verification")
        }
    }

    // Xcode export may re-sign helpers and change their requirements/entitlements.
    // Verify the signed copy, then hash compiled bytes without signing metadata.
    static func executableDigest(_ url: URL) throws -> String {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: directory) }
        let copy = directory.appendingPathComponent("llama-server")
        try fm.copyItem(at: url, to: copy)
        for arguments in [["--verify", "--strict", copy.path], ["--remove-signature", copy.path]] {
            try Task.checkCancellation()
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            tool.arguments = arguments
            tool.standardOutput = FileHandle.nullDevice
            tool.standardError = FileHandle.nullDevice
            try tool.run()
            tool.waitUntilExit()
            guard tool.terminationStatus == 0 else { throw NativeModelRuntime.failure("Packaged runtime signature verification failed. Please reinstall Aotia.") }
        }
        return try digest(copy)
    }

    static func digest(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let bytes = try file.read(upToCount: 1_048_576), !bytes.isEmpty {
            try Task.checkCancellation()
            hash.update(data: bytes)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

enum NativeRuntimePaths {
    static var dataDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Aotia", isDirectory: true)
    }
    static var clientDirectory: URL { dataDirectory.appendingPathComponent("runtime", isDirectory: true) }
    static var resources: URL { Bundle.main.resourceURL!.appendingPathComponent("LocalRuntime", isDirectory: true) }
}

@MainActor
final class NativeModelRuntime {
    let resources: URL
    let dataDirectory: URL
    let port: UInt16
    var modelDirectory: URL { dataDirectory.appendingPathComponent("models", isDirectory: true) }
    private var stateDirectory: URL { dataDirectory.appendingPathComponent("runtime", isDirectory: true) }
    private var binary: URL { resources.appendingPathComponent("llama-server") }
    private var process: Process?
    private var activeProfile: NativeRuntimeProfile?
    private var key = ""
    private var lockDescriptor: Int32 = -1
    private var quitObserver: NSObjectProtocol?
    private let session: URLSession

    var isRunning: Bool { process?.isRunning == true }
    var activeAlias: String? { isRunning ? activeProfile?.alias : nil }

    init(resources: URL = NativeRuntimePaths.resources, dataDirectory: URL = NativeRuntimePaths.dataDirectory, port: UInt16 = 18089) {
        self.resources = resources
        self.dataDirectory = dataDirectory
        self.port = port
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 2
        configuration.connectionProxyDictionary = [:]
        session = URLSession(configuration: configuration)
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.terminateOnExit() }
        }
    }

    func modelURL(_ profile: NativeRuntimeProfile) -> URL {
        profile.alias == NativeRuntimeProfile.light.alias
            ? resources.appendingPathComponent("models").appendingPathComponent(profile.filename)
            : modelDirectory.appendingPathComponent(profile.filename)
    }

    func start(_ profile: NativeRuntimeProfile) async throws {
        let weights = modelURL(profile)
        let executable = binary
        let manifestURL = resources.appendingPathComponent("manifest.json")
        let validation = Task.detached {
            try profile.validate(weights)
            var manifest = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: manifestURL))
            guard manifest["sourceRevision"] == "1e411d8f5a1e23525fa3265dfb4bd76265465397",
                  manifest["sourceArchiveSHA256"] == "e7b9788ae7d41bf388ce4f89d38d372ed17aab2c2da1169f7620acb8419c8e51",
                  manifest["GGML_METAL"] == "OFF", manifest["minimumSystemVersion"] == "26.0",
                  try NativeRuntimeProfile.executableDigest(executable) == manifest["executableSHA256"] else {
                throw Self.failure("Packaged runtime verification failed. Please reinstall Aotia.")
            }
            manifest["binarySHA256"] = try NativeRuntimeProfile.digest(executable)
            return manifest
        }
        let manifest = try await withTaskCancellationHandler { try await validation.value } onCancel: { validation.cancel() }
        try Task.checkCancellation()
        if activeAlias == profile.alias, try await ready(profile) { return }
        let previous = isRunning ? activeProfile : nil
        try await stop()
        do {
            try await launch(profile, manifest: manifest)
        } catch {
            let original = error
            try? await stop()
            if let previous, !Task.isCancelled {
                do { try await start(previous) }
                catch { throw Self.failure("Model switch failed: \(original.localizedDescription). Previous model could not restart: \(error.localizedDescription)") }
            }
            throw original
        }
    }

    func stop() async throws {
        guard let owned = process else { releaseLock(); return }
        if owned.isRunning { owned.terminate() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while owned.isRunning {
            guard ContinuousClock.now < deadline else { throw Self.failure("Local model did not stop. Quit Aotia and try again.") }
            // Cleanup must finish even if the initiating translation was cancelled.
            await Task.detached { try? await Task.sleep(for: .milliseconds(50)) }.value
        }
        process = nil
        activeProfile = nil
        releaseLock()
    }

    func terminateOnExit() {
        if process?.isRunning == true { process?.terminate() }
    }

    private func launch(_ profile: NativeRuntimeProfile, manifest: [String: String]) async throws {
        #if !arch(arm64)
        throw Self.failure("Local Hy-MT2 models require an Apple Silicon Mac.")
        #endif
        let fm = FileManager.default
        try fm.createDirectory(at: stateDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stateDirectory.path)
        let descriptor = open(stateDirectory.appendingPathComponent("owner.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw Self.failure("Cannot open the local runtime lock.") }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            throw Self.failure("Another Aotia instance is using the local model. Quit it and retry.")
        }
        lockDescriptor = descriptor
        do {
            try assertPortAvailable()
            var random = [UInt8](repeating: 0, count: 32)
            guard SecRandomCopyBytes(kSecRandomDefault, random.count, &random) == errSecSuccess else { throw Self.failure("Cannot generate local runtime credentials.") }
            key = Data(random).base64EncodedString()
            let keyURL = stateDirectory.appendingPathComponent("hymt-runtime.key")
            try writePrivate(Data(key.utf8), to: keyURL)
            let logURL = stateDirectory.appendingPathComponent("hymt-server.log")
            try writePrivate(Data(), to: logURL)
            let log = try FileHandle(forWritingTo: logURL)
            defer { try? log.close() }
            let child = Process()
            child.executableURL = binary
            child.arguments = ["-m", modelURL(profile).path, "--alias", profile.alias,
                "--host", "127.0.0.1", "--port", String(port), "-ngl", "0", "-c", "8192", "-np", "1",
                "--jinja", "--no-ui", "--offline", "--cors-origins", "http://127.0.0.1:\(port)",
                "--no-cors-credentials", "--api-key-file", keyURL.path]
            child.standardInput = FileHandle.nullDevice
            child.standardOutput = log
            child.standardError = log
            child.environment = ["PATH": "/usr/bin:/bin", "HOME": fm.homeDirectoryForCurrentUser.path]
            try Task.checkCancellation()
            try child.run()
            process = child
            activeProfile = profile
            let deadline = ContinuousClock.now.advanced(by: .seconds(120))
            while true {
                try Task.checkCancellation()
                guard child.isRunning else { throw Self.failure("Local model exited during startup. See hymt-server.log in Aotia's data folder.") }
                if try await ready(profile) { break }
                guard ContinuousClock.now < deadline else { throw Self.failure("Local model did not become ready within 120 seconds.") }
                try await Task.sleep(for: .milliseconds(200))
            }
            var provenance = manifest
            provenance["runtimeSourceRevision"] = manifest["sourceRevision"]
            provenance["runtimeBinarySHA256"] = manifest["binarySHA256"]
            provenance["modelAlias"] = profile.alias
            provenance["loadedModelSHA256"] = profile.sha
            provenance["officialModelSHA256"] = profile.officialSHA
            provenance["modelBytes"] = String(profile.bytes)
            provenance["contextTokens"] = "8192"
            provenance["promptKVCache"] = "disabled"
            provenance["backend"] = "CPU-only build (ARM NEON STQ)"
            try writePrivate(JSONEncoder().encode(provenance), to: stateDirectory.appendingPathComponent("hymt-runtime.json"))
            try writePrivate(JSONEncoder().encode(["profile": profile.alias == NativeRuntimeProfile.q4.alias ? "q4" : "light"]),
                to: stateDirectory.appendingPathComponent("model-choice.json"))
        } catch {
            try? await stop()
            throw error
        }
    }

    private func ready(_ profile: NativeRuntimeProfile) async throws -> Bool {
        guard process?.isRunning == true else { return false }
        do {
            let health = try await get("health")
            guard health["status"] as? String == "ok" else { return false }
            let response = try await get("v1/models")
            let models = response["data"] as? [[String: Any]] ?? []
            return models.contains { $0["id"] as? String == profile.alias }
        } catch is CancellationError { throw CancellationError() }
        catch let failure as URLError where failure.code == .cancelled { throw CancellationError() }
        catch { return false }
    }

    private func get(_ route: String) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/\(route)")!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Self.failure("Local model is not ready.") }
        return object
    }

    private func assertPortAvailable() throws {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Self.failure("Cannot check the local model port.") }
        defer { close(descriptor) }
        var reuse: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard result == 0 else { throw Self.failure("The local model port is in use. Stop the other local model service and retry.") }
    }

    private func writePrivate(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func releaseLock() {
        if lockDescriptor >= 0 { flock(lockDescriptor, LOCK_UN); close(lockDescriptor); lockDescriptor = -1 }
    }

    nonisolated static func failure(_ message: String) -> NSError {
        NSError(domain: "NativeModelRuntime", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
