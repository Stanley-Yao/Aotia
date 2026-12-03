import Foundation
import Darwin

@main
struct NativeRuntimeIntegrationTests {
    @MainActor
    static func main() async throws {
        guard CommandLine.arguments.count == 3 else { fatalError("Pass packaged LocalRuntime and verified Q4 model paths") }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("aotia-isolated-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let resources = URL(fileURLWithPath: CommandLine.arguments[1])
        let runtime = NativeModelRuntime(resources: resources, dataDirectory: root, port: 18090)
        do {
            try await runtime.start(.light)
            precondition(runtime.activeAlias == NativeRuntimeProfile.light.alias)
            let keyURL = root.appendingPathComponent("runtime/hymt-runtime.key")
            let originalKey = try Data(contentsOf: keyURL)
            let permissions = try fm.attributesOfItem(atPath: keyURL.path)[.posixPermissions] as? Int
            precondition(permissions == 0o600, "Local API credentials must not be readable by other users")
            try await runtime.start(.light)
            let reusedKey = try Data(contentsOf: keyURL)
            precondition(reusedKey == originalKey, "Reusing a healthy model must not rotate credentials under callers")
            do { try await runtime.start(.q4); fatalError("Missing optional Q4 must not stop working light model") } catch {}
            precondition(runtime.activeAlias == NativeRuntimeProfile.light.alias)
            let intruder = NativeModelRuntime(resources: resources, dataDirectory: root.appendingPathComponent("second"), port: 18090)
            do { try await intruder.start(.light); fatalError("An unrelated listener must not be adopted or killed") } catch {}
            precondition(runtime.isRunning && !intruder.isRunning)
            precondition(!fm.fileExists(atPath: root.appendingPathComponent("second/runtime/hymt-runtime.key").path), "Port conflict must fail before replacing credentials")
            try await translate(port: 18090, keyURL: keyURL, alias: NativeRuntimeProfile.light.alias)
            print("PASS isolated light translation, private credentials, reuse, missing Q4, unrelated listener")
            try fm.createDirectory(at: runtime.modelDirectory, withIntermediateDirectories: true)
            try fm.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[2]), to: runtime.modelDirectory.appendingPathComponent(NativeRuntimeProfile.q4.filename))
            try await runtime.start(.q4)
            try await translate(port: 18090, keyURL: keyURL, alias: NativeRuntimeProfile.q4.alias)
            try await runtime.start(.light)
            precondition(runtime.activeAlias == NativeRuntimeProfile.light.alias)
            try await runtime.stop()
            precondition(!runtime.isRunning)
            print("PASS Q4 translation, model switching and owned process stop")
            let cancelled = Task { @MainActor in try await runtime.start(.light) }
            cancelled.cancel()
            do { try await cancelled.value; fatalError("Cancelled launch must not leave a process") } catch {}
            precondition(!runtime.isRunning)
            try await runtime.start(.light)
            runtime.terminateOnExit()
            try await runtime.stop()
            precondition(!runtime.isRunning)
            print("PASS cancellation and normal app quit cleanup")
        } catch {
            try? await runtime.stop()
            throw error
        }
    }

    static func translate(port: UInt16, keyURL: URL, alias: String) async throws {
        let key = try String(contentsOf: keyURL, encoding: .utf8)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/v1/chat/completions")!, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": alias, "messages": [["role": "user", "content": "将以下文本翻译成简体中文,注意只需要输出翻译后的结果,不要额外解释:\nHello, where is the nearest train station?"]], "temperature": 0, "max_tokens": 128, "stream": false, "cache_prompt": false])
        let (data, response) = try await URLSession.shared.data(for: request)
        precondition((response as? HTTPURLResponse)?.statusCode == 200)
        let result = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        precondition(result["model"] as? String == alias, "Selected model must actually perform inference")
        let choice = (result["choices"] as! [[String: Any]])[0]
        let output = (choice["message"] as! [String: Any])["content"] as! String
        precondition(choice["finish_reason"] as? String == "stop" && output.contains("车站"), "Complete translation must preserve the train station question")
    }
}
