import Foundation
import Combine
import CryptoKit
import Security

protocol LicenseStorage {
    func read() throws -> Data?
    func write(_ data: Data) throws
}

struct KeychainLicenseStorage: LicenseStorage {
    // Self-built copies must not read or overwrite the official app's trial/license record.
    private let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.aotia.opensource.licensing",
        kSecAttrAccount as String: "device-license-trial-v1"
    ]

    func read() throws -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw LicenseFailure.storage }
        return data
    }

    func write(_ data: Data) throws {
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var request = query
            request[kSecValueData as String] = data
            request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(request as CFDictionary, nil) == errSecSuccess else { throw LicenseFailure.storage }
        } else if status != errSecSuccess { throw LicenseFailure.storage }
    }
}

enum LicenseFailure: Error {
    case storage, invalidLicense, configuration, clock, expired, activation, network

    func message(chinese: Bool) -> String {
        switch self {
        case .storage: return chinese ? "无法读取或保存钥匙串授权记录。请检查钥匙串访问权限。" : "Cannot read or save the license record. Check Keychain access."
        case .invalidLicense: return chinese ? "授权签名或设备信息无效。" : "The license signature or device information is invalid."
        case .configuration: return chinese ? "授权验证尚未配置。" : "License verification is not configured."
        case .clock: return chinese ? "系统时间已回退，请恢复正确时间后重试。" : "The system clock moved backwards. Restore the correct time and retry."
        case .expired: return chinese ? "\(LicenseRecord.trialDurationDays) 天试用已结束。请在设置中激活授权以继续翻译和润色。" : "Your \(LicenseRecord.trialDurationDays)-day trial has ended. Activate a license in Settings to continue translating and rephrasing."
        case .activation: return chinese ? "激活失败，请检查激活码或稍后重试。" : "Activation failed. Check the activation code or try again later."
        case .network: return chinese ? "无法连接激活服务，请检查网络后重试。" : "Cannot connect to the activation service. Check your connection and retry."
        }
    }
}

struct LicensePayload: Codable {
    let v: Int
    let product: String
    let licenseId: String
    let deviceId: String
    let seats: Int
    let issuedAt: Int64
    let environment: String
}

struct LicenseRecord: Codable {
    static let trialDurationDays = 30

    let deviceUUID: String
    let firstSeen: TimeInterval
    var lastSeen: TimeInterval
    var license: String?

    var deviceId: String { SHA256.hash(data: Data(deviceUUID.utf8)).map { String(format: "%02x", $0) }.joined() }

    func trialDaysRemaining(now: TimeInterval) throws -> Int {
        guard UUID(uuidString: deviceUUID) != nil, firstSeen.isFinite, lastSeen.isFinite,
              firstSeen > 0, lastSeen >= firstSeen, now.isFinite else { throw LicenseFailure.storage }
        guard now >= lastSeen - 300, now >= firstSeen - 300 else { throw LicenseFailure.clock }
        return max(0, Int(ceil((firstSeen + Double(Self.trialDurationDays) * 86_400 - max(firstSeen, now)) / 86_400)))
    }
}

enum LicenseVerifier {
    static func verify(_ token: String, deviceId: String, configuration: LicenseConfiguration) throws -> LicensePayload {
        guard let keyData = Data(base64Encoded: configuration.publicKeyBase64), keyData.count == 32,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else { throw LicenseFailure.configuration }
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let payloadData = decode(String(parts[0])), let signature = decode(String(parts[1])),
              key.isValidSignature(signature, for: payloadData),
              let payload = try? JSONDecoder().decode(LicensePayload.self, from: payloadData),
              payload.v == 1, payload.product == "aotia", payload.environment == configuration.environment,
              payload.seats == 1, !payload.licenseId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              payload.issuedAt > 0, payload.deviceId == deviceId, deviceId.count == 64,
              deviceId.allSatisfy({ "0123456789abcdef".contains($0) }) else { throw LicenseFailure.invalidLicense }
        return payload
    }

    private static func decode(_ value: String) -> Data? {
        guard !value.isEmpty, value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        let base64 = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4))
    }
}

@MainActor
final class LicenseManager: ObservableObject {
    @Published private(set) var isLicensed = false
    @Published private(set) var trialDaysRemaining = 0
    @Published private(set) var isActivating = false
    @Published private(set) var isRecovering = false
    @Published private(set) var failure: LicenseFailure?
    private let storage: any LicenseStorage
    private let configuration: LicenseConfiguration
    private let now: () -> Date
    private var record: LicenseRecord?
    private var entitlementOperation: UUID?

    var recoveryConfiguration: LicenseConfiguration { configuration }
    var recoveryDeviceId: String? { record?.deviceId }

    init(storage: any LicenseStorage = KeychainLicenseStorage(), configuration: LicenseConfiguration = .current, now: @escaping () -> Date = Date.init) {
        self.storage = storage
        self.configuration = configuration
        self.now = now
        do {
            if let data = try storage.read() { record = try JSONDecoder().decode(LicenseRecord.self, from: data) }
            else {
                let timestamp = now().timeIntervalSince1970
                let initial = LicenseRecord(deviceUUID: UUID().uuidString, firstSeen: timestamp, lastSeen: timestamp)
                try storage.write(JSONEncoder().encode(initial))
                record = initial
            }
            _ = refreshAccess()
        } catch { failure = .storage }
    }

    @discardableResult func refreshAccess() -> Bool {
        isLicensed = false
        trialDaysRemaining = 0
        guard var current = record else { failure = .storage; return false }
        do {
            // Validate the persistent record even when a license is present.
            guard UUID(uuidString: current.deviceUUID) != nil else { throw LicenseFailure.storage }
            if let token = current.license {
                _ = try LicenseVerifier.verify(token, deviceId: current.deviceId, configuration: configuration)
                isLicensed = true
                failure = nil
                return true
            }
            let timestamp = now().timeIntervalSince1970
            trialDaysRemaining = try current.trialDaysRemaining(now: timestamp)
            current.lastSeen = max(current.lastSeen, timestamp)
            try storage.write(JSONEncoder().encode(current))
            record = current
            failure = trialDaysRemaining > 0 ? nil : .expired
            return trialDaysRemaining > 0
        } catch let error as LicenseFailure { failure = error }
        catch { failure = .storage }
        trialDaysRemaining = 0
        return false
    }

    func blockedMessage(chinese: Bool) -> String { (failure ?? .expired).message(chinese: chinese) }

    func beginRecovery() throws -> UUID {
        guard !isActivating, record != nil else { throw LicenseFailure.storage }
        let operation = UUID()
        entitlementOperation = operation
        isRecovering = true
        return operation
    }

    func cancelRecovery(_ operation: UUID) {
        guard entitlementOperation == operation else { return }
        entitlementOperation = nil
        isRecovering = false
    }

    func installRecoveredLicense(_ token: String, operation: UUID) throws {
        guard !Task.isCancelled, entitlementOperation == operation, isRecovering,
              var current = record else { throw CancellationError() }
        _ = try LicenseVerifier.verify(token, deviceId: current.deviceId, configuration: configuration)
        current.license = token
        try storage.write(JSONEncoder().encode(current))
        record = current
        entitlementOperation = nil
        isRecovering = false
        _ = refreshAccess()
    }

    func activate(code: String) async {
        guard !isActivating, var current = record else { return }
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 512 else { failure = .activation; return }
        guard let key = Data(base64Encoded: configuration.publicKeyBase64), key.count == 32 else { failure = .configuration; return }
        let operation = UUID()
        entitlementOperation = operation
        isRecovering = false
        isActivating = true
        defer { isActivating = false }
        do {
            var request = URLRequest(url: configuration.activationURL)
            request.httpMethod = "POST"
            request.timeoutInterval = 30
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(["activationCode": trimmed, "deviceId": current.deviceId])
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse, response.statusCode == 200,
                  data.count <= 16_384 else { throw LicenseFailure.activation }
            struct ActivationResponse: Decodable { let license: String }
            guard let result = try? JSONDecoder().decode(ActivationResponse.self, from: data) else { throw LicenseFailure.activation }
            _ = try LicenseVerifier.verify(result.license, deviceId: current.deviceId, configuration: configuration)
            guard !Task.isCancelled, entitlementOperation == operation else { return }
            // Access checks can advance the trial clock while activation is in flight.
            current = record ?? current
            current.license = result.license
            try storage.write(JSONEncoder().encode(current))
            record = current
            _ = refreshAccess()
        } catch let error as LicenseFailure { failure = error }
        catch is URLError { failure = .network }
        catch { failure = .storage }
    }
}
