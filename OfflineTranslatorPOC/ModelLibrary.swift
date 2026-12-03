import Foundation

struct LocalModelFile: Identifiable {
    let url: URL
    let bytes: Int64
    var activeFilename: String? = nil
    var id: String { url.lastPathComponent }
    var role: String {
        let choice = url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("runtime/model-choice.json")
        let data = try? Data(contentsOf: choice)
        let info = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
        let active = activeFilename ?? (info?["profile"] == "q4" ? "Hy-MT2-1.8B-Q4_K_M.gguf" : "Hy-MT2-1.8B-1.25Bit-STQ43.gguf")
        if id == active { return "当前使用" }
        if ["Hy-MT2-1.8B-1.25Bit-STQ43.gguf", "Hy-MT2-1.8B-Q4_K_M.gguf"].contains(id) { return "可用，未使用" }
        if id == "Hy-MT2-1.8B-1.25Bit.gguf" { return "原始权重（保留）" }
        return "已导入，尚未接入运行时"
    }
}

enum ModelLibrary {
    static func files(in directory: URL) throws -> [LocalModelFile] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
            .filter { $0.pathExtension.lowercased() == "gguf" }
            .compactMap { url in
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard values.isRegularFile == true else { return nil }
                return LocalModelFile(url: url, bytes: Int64(values.fileSize ?? 0))
            }
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    static func importFile(_ source: URL, into directory: URL) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard source.pathExtension.lowercased() == "gguf", values.isRegularFile == true, values.isSymbolicLink != true else {
            throw failure("Not a regular GGUF model: \(source.lastPathComponent)")
        }
        let file = try FileHandle(forReadingFrom: source)
        defer { try? file.close() }
        let header = try file.read(upToCount: 8) ?? Data()
        guard header.count == 8, Array(header.prefix(4)) == [0x47, 0x47, 0x55, 0x46],
              [UInt8(2), UInt8(3)].contains(header[4]), header[5...7].allSatisfy({ $0 == 0 }) else {
            throw failure("Invalid or unsupported GGUF header: \(source.lastPathComponent)")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(source.lastPathComponent)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw failure("File already exists; nothing was overwritten: \(source.lastPathComponent)")
        }
        let staging = directory.appendingPathComponent(".\(UUID().uuidString).importing")
        defer { try? FileManager.default.removeItem(at: staging) }
        try FileManager.default.copyItem(at: source, to: staging)
        try FileManager.default.moveItem(at: staging, to: destination)
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "ModelLibrary", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
