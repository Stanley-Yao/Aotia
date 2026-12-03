import Foundation

@main
struct NativeRuntimeSignatureTests {
    static func main() throws {
        let original = URL(fileURLWithPath: CommandLine.arguments[1])
        let exported = URL(fileURLWithPath: CommandLine.arguments[2])
        let before = try NativeRuntimeProfile.digest(original)
        let after = try NativeRuntimeProfile.digest(exported)
        precondition(before != after, "Fixture must represent Xcode re-signing the helper")
        let canonical = try NativeRuntimeProfile.executableDigest(original)
        let canonicalExport = try NativeRuntimeProfile.executableDigest(exported)
        precondition(canonical == canonicalExport, "Xcode signing metadata must not invalidate identical compiled inference code")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let tampered = root.appendingPathComponent("llama-server")
        try fm.copyItem(at: original, to: tampered)
        let file = try FileHandle(forUpdating: tampered)
        try file.seek(toOffset: 8192)
        let byte = try file.read(upToCount: 1)![0]
        try file.seek(toOffset: 8192)
        try file.write(contentsOf: Data([byte ^ 1]))
        try file.close()
        do { _ = try NativeRuntimeProfile.executableDigest(tampered); fatalError("Changed executable bytes must fail signature validation") } catch {}
        print("PASS export re-signing preserves code digest; tampered executable is rejected")
    }
}
