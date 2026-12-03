import Foundation
import Combine

@MainActor
final class RuntimeSettings: ObservableObject {
    @Published var status = "尚未检测"
    @Published var isBusy = false
    @Published var error = ""
    @Published var models: [LocalModelFile] = []
    @Published var downloadedBytes: Int64 = 0
    @Published var isDownloadingQ4 = false
    @Published var isVerifyingQ4 = false
    @Published var q4DownloadMessage = ""
    private var q4DownloadID: UUID?
    private var q4DownloadTask: Task<Void, Never>?
    private let native = NativeModelRuntime()
    var modelURL: URL { native.modelURL(HyMTTranslationEngine.currentModelID == "hy-mt2-1.8b-q4" ? .q4 : .light) }
    var modelDirectory: URL { native.modelDirectory }

    var q4NeedsRepair: Bool { error.contains("Selected model is missing or failed checksum verification") }
    var q4Installed: Bool { models.contains { $0.id == Q4ModelDownload.filename && $0.bytes == Q4ModelDownload.bytes } }

    func downloadQ4() {
        guard !isBusy else { return }
        refreshModels()
        guard !q4Installed else { return }
        let directory = modelDirectory
        let downloadID = UUID()
        q4DownloadID = downloadID
        isBusy = true
        isDownloadingQ4 = true
        downloadedBytes = 0
        q4DownloadMessage = "正在下载模型…"
        q4DownloadTask = Task {
            defer {
                isBusy = false
                isDownloadingQ4 = false
                isVerifyingQ4 = false
                q4DownloadTask = nil
                q4DownloadID = nil
                refreshModels()
            }
            do {
                try await Q4ModelDownload.download(into: directory) { [self] received in
                    Task { @MainActor in
                        guard self.q4DownloadID == downloadID, self.isDownloadingQ4, !self.isVerifyingQ4 else { return }
                        // Avoid publishing every network packet to the entire app.
                        if received - self.downloadedBytes >= 1_048_576 || received == Q4ModelDownload.bytes { self.downloadedBytes = received }
                    }
                } verifying: { [self] in
                    Task { @MainActor in
                        guard self.q4DownloadID == downloadID, self.isDownloadingQ4 else { return }
                        self.isVerifyingQ4 = true
                        self.q4DownloadMessage = "正在校验模型…"
                    }
                }
                q4DownloadMessage = "模型已下载，可开始翻译。"
            } catch is CancellationError {
                q4DownloadMessage = "下载已取消，可重新下载。"
            } catch let failure as URLError where failure.code == .cancelled {
                q4DownloadMessage = "下载已取消，可重新下载。"
            } catch {
                q4DownloadMessage = error.localizedDescription
            }
        }
    }

    func cancelQ4Download() { q4DownloadTask?.cancel() }

    func refreshModels() {
        do {
            try FileManager.default.createDirectory(at: modelDirectory, withIntermediateDirectories: true)
            models = try ModelLibrary.files(in: modelDirectory)
            models += try ModelLibrary.files(in: native.modelURL(.light).deletingLastPathComponent())
            let active = HyMTTranslationEngine.currentModelID == NativeRuntimeProfile.q4.alias ? NativeRuntimeProfile.q4.filename : NativeRuntimeProfile.light.filename
            models = models.map { model in
                var entry = model
                entry.activeFilename = active
                return entry
            }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        }
        catch { models = []; self.error = error.localizedDescription }
    }

    func importModels(_ urls: [URL]) async {
        guard !isBusy, !urls.isEmpty else { return }
        isBusy = true
        error = ""
        defer { isBusy = false; refreshModels() }
        let directory = modelDirectory
        for url in urls {
            do { try await Task.detached { try ModelLibrary.importFile(url, into: directory) }.value }
            catch {
                self.error += (self.error.isEmpty ? "" : "\n") + error.localizedDescription
            }
        }
    }

    func useModel(_ modelID: String) async throws {
        try await withModel(modelID) {}
    }

    func withModel(_ modelID: String, operation: @MainActor () async throws -> Void) async throws {
        while isBusy { try await Task.sleep(for: .milliseconds(50)) }
        try Task.checkCancellation()
        isBusy = true
        error = ""
        defer { isBusy = false; refreshModels() }
        guard ["hy-mt2-1.8b-q4", "hy-mt2-1.8b-1.25bit"].contains(modelID) else { throw HyMTError.wrongModel }
        do {
            refreshModels()
            if modelID == "hy-mt2-1.8b-q4", !q4Installed { throw Q4ModelDownload.failure("请先下载 Hy-MT2 Q4 模型，再开始翻译。") }
            try await execute("switch", profile: modelID == "hy-mt2-1.8b-q4" ? "q4" : "light")
            try await HyMTTranslationEngine(modelID: modelID).prepare()
            status = "混元模型运行中"
            try await operation()
        } catch {
            self.error = error.localizedDescription
            status = "操作失败"
            throw error
        }
    }

    func run(_ command: String, profile: String? = nil) async {
        guard !isBusy, ["status", "start", "stop", "switch"].contains(command) else { return }
        isBusy = true
        error = ""
        defer { isBusy = false }
        if command == "status" {
            do {
                try await HyMTTranslationEngine(modelID: HyMTTranslationEngine.currentModelID).prepare()
                status = "混元模型运行中"
            } catch HyMTError.unavailable {
                status = "混元模型未运行"
            } catch { status = "混元模型未就绪"; self.error = error.localizedDescription }
            return
        }
        do {
            try await execute(command, profile: profile)
            if command == "start" { status = "混元模型已启动" }
            else if command == "stop" { status = "混元模型已停止" }
            else { status = "混元模型运行中" }
        } catch { self.error = error.localizedDescription; status = "操作失败" }
    }
    private func execute(_ command: String, profile: String?) async throws {
        if command == "stop" { try await native.stop(); return }
        let selected = profile == "q4" || (profile == nil && HyMTTranslationEngine.currentModelID == "hy-mt2-1.8b-q4")
            ? NativeRuntimeProfile.q4 : NativeRuntimeProfile.light
        try await native.start(selected)
    }
}
