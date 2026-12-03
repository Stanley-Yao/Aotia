import Foundation
import CoreFoundation
import CryptoKit

struct CrashReport: Codable, Sendable, Equatable {
    struct Frame: Codable, Sendable, Equatable {
        let binaryUUID: String
        let offset: Int64
        let module: String
    }
    let v: Int
    let appVersion: String
    let build: String
    let osVersion: String
    let architecture: String
    let exceptionType: Int
    let signal: Int
    let frames: [Frame]

    var isValid: Bool {
        v == 1 && Self.matches(appVersion, "[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}") &&
        Self.matches(osVersion, "[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}") &&
        Self.matches(build, "[1-9][0-9]{0,7}") && (Int(build) ?? 0) > 0 &&
        ["arm64", "x86_64"].contains(architecture) && (0...32).contains(exceptionType) &&
        (0...64).contains(signal) && frames.count <= 64 && frames.allSatisfy {
            Self.matches($0.binaryUUID, "[A-Fa-f0-9]{8}(-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}") &&
            (0...1_099_511_627_776).contains($0.offset) && ["app", "sparkle"].contains($0.module)
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    var fingerprint: String {
        SHA256.hash(data: (try? encoded()) ?? Data()).map { String(format: "%02x", $0) }.joined()
    }

    static func sanitize(appVersion: String, build: String, osVersion: String, architecture: String,
                         exceptionType: NSNumber?, signal: NSNumber?, callStackJSON: Data) -> CrashReport? {
        guard callStackJSON.count <= 1_048_576, boundedJSON(callStackJSON),
              let object = try? JSONSerialization.jsonObject(with: callStackJSON) as? [String: Any],
              let tree = (object["callStackTree"] as? [String: Any]) ?? (object["callStacks"] == nil ? nil : object),
              let stacks = tree["callStacks"] as? [[String: Any]],
              let normalizedOS = numericOSVersion(osVersion) else { return nil }
        var frames: [Frame] = []
        var visited = 0
        func visit(_ nodes: [[String: Any]], depth: Int) {
            guard depth <= 64 else { return }
            for node in nodes {
                guard frames.count < 64, visited < 4096 else { return }
                visited += 1
                if let name = node["binaryName"] as? String,
                   ["Aotia", "OfflineTranslatorPOC", "Sparkle"].contains(name),
                   let uuid = node["binaryUUID"] as? String,
                   matches(uuid, "[A-Fa-f0-9]{8}(-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}"),
                   let offset = integer(node["offsetIntoBinaryTextSegment"] as? NSNumber, maximum: 1_099_511_627_776) {
                    frames.append(Frame(binaryUUID: uuid.lowercased(), offset: offset, module: name == "Sparkle" ? "sparkle" : "app"))
                }
                if let children = node["subFrames"] as? [[String: Any]] { visit(children, depth: depth + 1) }
            }
        }
        for stack in stacks.prefix(256) where stack["threadAttributed"] as? Bool == true {
            if let roots = stack["callStackRootFrames"] as? [[String: Any]] { visit(roots, depth: 0) }
        }
        let report = CrashReport(v: 1, appVersion: appVersion, build: build, osVersion: normalizedOS,
                                 architecture: architecture, exceptionType: Int(integer(exceptionType, maximum: 32) ?? 0),
                                 signal: Int(integer(signal, maximum: 64) ?? 0), frames: frames)
        return report.isValid ? report : nil
    }

    private static func integer(_ value: NSNumber?, maximum: Int64) -> Int64? {
        guard let value, CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite,
              value.doubleValue >= 0, value.doubleValue <= Double(maximum),
              value.doubleValue.rounded(.towardZero) == value.doubleValue else { return nil }
        return value.int64Value
    }

    private static func matches(_ string: String, _ pattern: String) -> Bool {
        string.range(of: "^(?:" + pattern + ")$", options: .regularExpression) != nil
    }

    private static func numericOSVersion(_ raw: String) -> String? {
        guard raw.count <= 128,
              let match = raw.range(of: "^(?:(?:macOS|Version) )?[0-9]{1,3}\\.[0-9]{1,3}(?:\\.[0-9]{1,3})?(?= |$)", options: .regularExpression),
              let numeric = raw[match].range(of: "[0-9].*", options: .regularExpression) else { return nil }
        let version = String(raw[match][numeric])
        return version.split(separator: ".").count == 2 ? version + ".0" : version
    }

    // Bound nesting before Foundation parses an untrusted recursive call tree.
    private static func boundedJSON(_ data: Data) -> Bool {
        var depth = 0
        var quoted = false
        var escaped = false
        for byte in data {
            if quoted {
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { quoted = false }
            } else if byte == 34 { quoted = true }
            else if byte == 123 || byte == 91 { depth += 1; if depth > 140 { return false } }
            else if byte == 125 || byte == 93 { depth -= 1; if depth < 0 { return false } }
        }
        return depth == 0 && !quoted
    }
}
