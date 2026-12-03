import Foundation
import Darwin

@main
struct NativeRuntimeFailureTests {
    @MainActor
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("aotia-failures-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let resources = root.appendingPathComponent("resources")
        try fm.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[1]), to: resources)
        let real = resources.appendingPathComponent("real-server")
        let binary = resources.appendingPathComponent("llama-server")
        try fm.moveItem(at: binary, to: real)
        let marker = root.appendingPathComponent("fail-alias")
        let script = """
        #!/bin/sh
        fail=$(/bin/cat '\(marker.path)' 2>/dev/null || true)
        for arg in "$@"; do
          if [ -n "$fail" ] && [ "$arg" = "$fail" ]; then exit 42; fi
        done
        exec '\(real.path)' "$@"
        """
        try script.write(to: binary, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        try updateManifest(resources)
        let runtime = NativeModelRuntime(resources: resources, dataDirectory: root.appendingPathComponent("data"), port: 18091)
        try fm.createDirectory(at: runtime.modelDirectory, withIntermediateDirectories: true)
        let q4 = runtime.modelDirectory.appendingPathComponent(NativeRuntimeProfile.q4.filename)
        try fm.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[2]), to: q4)
        do {
            try await runtime.start(.light)
            try NativeRuntimeProfile.q4.alias.write(to: marker, atomically: true, encoding: .utf8)
            do { try await runtime.start(.q4); fatalError("Forced Q4 startup failure must be reported") } catch {}
            precondition(runtime.activeAlias == NativeRuntimeProfile.light.alias, "A failed switch must restore a verified working model")
            try fm.removeItem(at: marker)
            try await runtime.start(.q4)
            // Modify the dormant last byte after loading; never touch the source model.
            let file = try FileHandle(forUpdating: q4)
            try file.seek(toOffset: UInt64(NativeRuntimeProfile.q4.bytes - 1))
            let byte = try file.read(upToCount: 1)![0]
            try file.seek(toOffset: UInt64(NativeRuntimeProfile.q4.bytes - 1))
            try file.write(contentsOf: Data([byte ^ 1]))
            try file.close()
            try NativeRuntimeProfile.light.alias.write(to: marker, atomically: true, encoding: .utf8)
            do { try await runtime.start(.light); fatalError("Forced light startup failure must be reported") } catch {}
            precondition(!runtime.isRunning, "Rollback must never reload Q4 weights changed since their previous startup")
            print("PASS failed switch restores verified model; corrupted rollback model is rejected")
        } catch { try? await runtime.stop(); throw error }

        // A real child that delays SIGTERM makes a cancelled cleanup measurable.
        let source = root.appendingPathComponent("slow-exit.c")
        let childReady = root.appendingPathComponent("child-ready")
        let childSource = """
        #include <signal.h>
        #include <unistd.h>
        #include <fcntl.h>
        volatile sig_atomic_t done=0;
        void stop(int s){done=1;}
        int main(){
          signal(SIGTERM,stop);
          int fd=open("\(childReady.path)", O_CREAT|O_WRONLY,0600); close(fd);
          while(!done)usleep(10000);
          usleep(400000);
          return 0;
        }
        """
        try childSource.write(to: source, atomically: true, encoding: .utf8)
        let compile = Process()
        compile.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        compile.arguments = ["clang", source.path, "-o", binary.path]
        try compile.run(); compile.waitUntilExit()
        precondition(compile.terminationStatus == 0)
        try updateManifest(resources)
        let cancelling = NativeModelRuntime(resources: resources, dataDirectory: root.appendingPathComponent("cancel-data"), port: 18092)
        let startup = Task { @MainActor in try await cancelling.start(.light) }
        while !cancelling.isRunning || !fm.fileExists(atPath: childReady.path) { try await Task.sleep(for: .milliseconds(10)) }
        let start = ContinuousClock.now
        let responsive = Task { @MainActor in
            try await Task.sleep(for: .milliseconds(20))
            return start.duration(to: .now)
        }
        let cpuBefore = cpuSeconds()
        startup.cancel()
        do { try await startup.value; fatalError("Cancelled in-flight startup must report cancellation") } catch {}
        let cpuUsed = cpuSeconds() - cpuBefore
        let latency = try await responsive.value
        precondition(latency < .milliseconds(200), "Cancellation cleanup must leave the main actor responsive")
        precondition(cpuUsed < 0.15, "Cancelled cleanup must wait asynchronously rather than burn CPU polling the child")
        precondition(!cancelling.isRunning, "Cancellation must reap the owned child before returning")
        print("PASS cancellation during startup cleans owned process without freezing main actor")
    }

    static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }

    static func updateManifest(_ resources: URL) throws {
        let url = resources.appendingPathComponent("manifest.json")
        var manifest = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", resources.appendingPathComponent("llama-server").path]
        sign.standardError = FileHandle.nullDevice
        try sign.run(); sign.waitUntilExit()
        precondition(sign.terminationStatus == 0)
        manifest["executableSHA256"] = try NativeRuntimeProfile.executableDigest(resources.appendingPathComponent("llama-server"))
        manifest["binarySHA256"] = try NativeRuntimeProfile.digest(resources.appendingPathComponent("llama-server"))
        try JSONEncoder().encode(manifest).write(to: url, options: .atomic)
    }
}
