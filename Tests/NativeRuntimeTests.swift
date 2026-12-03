import Foundation

@main
struct NativeRuntimeTests {
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let model = root.appendingPathComponent("fixture.gguf")
        try Data("abc".utf8).write(to: model)
        let profile = NativeRuntimeProfile(alias: "fixture", filename: "fixture.gguf", bytes: 3,
            sha: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", officialSHA: "fixture-source")
        try profile.validate(model)
        try Data("abd".utf8).write(to: model)
        do { try profile.validate(model); fatalError("Same-size substituted weights must never reach inference") } catch {}
        try Data("ab".utf8).write(to: model)
        do { try profile.validate(model); fatalError("Truncated weights must fail before stopping a working model") } catch {}
        try fm.removeItem(at: model)
        do { try profile.validate(model); fatalError("Missing optional Q4 must fail before runtime switch") } catch {}
        let source = root.appendingPathComponent("source")
        try Data("abc".utf8).write(to: source)
        try fm.createSymbolicLink(at: model, withDestinationURL: source)
        do { try profile.validate(model); fatalError("Model symlinks must not bypass artifact checks") } catch {}
        print("PASS native model artifact guards")
    }
}
