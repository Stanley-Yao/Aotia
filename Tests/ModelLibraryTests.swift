import Foundation

@main
struct ModelLibraryTests {
    static func main() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: root) }
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("local.GGUF")
        let bytes = Data([0x47, 0x47, 0x55, 0x46, 3, 0, 0, 0] + Array(repeating: UInt8(0), count: 24))
        try bytes.write(to: source)
        let target = root.appendingPathComponent("models")
        try ModelLibrary.importFile(source, into: target)
        let preservedSource = try Data(contentsOf: source)
        precondition(preservedSource == bytes, "Import must preserve the user's source file")
        let listed = try ModelLibrary.files(in: target)
        precondition(listed.count == 1 && listed[0].bytes == bytes.count, "Imported weights must appear with their real size")
        precondition(listed[0].role == "已导入，尚未接入运行时", "Import must never imply runtime compatibility or switch engines")
        try Data([1, 2, 3]).write(to: source)
        do { try ModelLibrary.importFile(source, into: target); fatalError("Invalid GGUF header must be rejected") } catch {}
        let preservedDestination = try Data(contentsOf: target.appendingPathComponent("local.GGUF"))
        precondition(preservedDestination == bytes, "A failed import must not corrupt existing weights")
        try bytes.write(to: source)
        do { try ModelLibrary.importFile(source, into: target); fatalError("Same-name model must not overwrite user's weights") } catch {}
        try Data().write(to: target.appendingPathComponent("LICENSE.txt"))
        let modelsOnly = try ModelLibrary.files(in: target)
        precondition(modelsOnly.count == 1, "Licenses and metadata are not loadable model entries")
        let link = root.appendingPathComponent("link.gguf")
        try manager.createSymbolicLink(at: link, withDestinationURL: source)
        do { try ModelLibrary.importFile(link, into: target); fatalError("Symlinks must not import a different target unexpectedly") } catch {}
        let directoryContents = try manager.contentsOfDirectory(atPath: target.path)
        precondition(directoryContents.allSatisfy { !$0.hasSuffix(".importing") }, "Staging files must not leak into the model directory")
        print("PASS: model imports preserve originals, reject invalid headers/symlinks, never overwrite, list real sizes, and stay separate from runtime selection")
    }
}
