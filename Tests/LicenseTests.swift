import Foundation
import CryptoKit

private final class MemoryStorage: LicenseStorage {
    var data: Data?
    var fails = false
    func read() throws -> Data? { if fails { throw LicenseFailure.storage }; return data }
    func write(_ data: Data) throws { if fails { throw LicenseFailure.storage }; self.data = data }
}

@main struct LicenseTests {
    @MainActor static func main() async throws {
        func tryResult<T>(_ operation: () throws -> T) -> T { try! operation() }
        guard CommandLine.arguments.count == 2 else { fatalError("Node-signed integration fixture is required") }
        struct NodeFixture: Decodable {
            let publicKeyBase64: String
            let license: String
            let deviceId: String
            let licenseId: String
        }
        let fixture = try JSONDecoder().decode(NodeFixture.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        let nodeConfiguration = LicenseConfiguration(activationURL: URL(string: "https://example.invalid")!, publicKeyBase64: fixture.publicKeyBase64, environment: "sandbox")
        let nodePayload = try LicenseVerifier.verify(fixture.license, deviceId: fixture.deviceId, configuration: nodeConfiguration)
        precondition(nodePayload.licenseId == fixture.licenseId && nodePayload.issuedAt == 1_800_000_000,
                     "CryptoKit must accept the exact backend wire payload, including its signed license identity and issue time")
        do {
            _ = try LicenseVerifier.verify(fixture.license, deviceId: String(repeating: "0", count: 64), configuration: nodeConfiguration)
            fatalError("A backend-signed license must still bind to its issued device")
        } catch {}
        let key = Curve25519.Signing.PrivateKey()
        let configuration = LicenseConfiguration(activationURL: URL(string: "https://example.invalid")!, publicKeyBase64: key.publicKey.rawRepresentation.base64EncodedString(), environment: "sandbox")
        let start = 1_800_000_000.0
        let record = LicenseRecord(deviceUUID: UUID().uuidString, firstSeen: start, lastSeen: start)
        func encode(_ data: Data) -> String { data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
        func token(device: String? = nil, environment: String = "sandbox", version: Int = 1, seats: Int = 1, product: String = "aotia") throws -> String {
            let payload = LicensePayload(v: version, product: product, licenseId: "test-license", deviceId: device ?? record.deviceId, seats: seats, issuedAt: Int64(start), environment: environment)
            let data = try JSONEncoder().encode(payload)
            return encode(data) + "." + encode(try key.signature(for: data))
        }
        func rejects(_ token: String, configuration: LicenseConfiguration? = nil) {
            do { _ = try LicenseVerifier.verify(token, deviceId: record.deviceId, configuration: configuration ?? configurationForTest); fatalError("Accepted an invalid license") } catch {}
        }
        let configurationForTest = configuration
        let valid = try token()
        _ = try LicenseVerifier.verify(valid, deviceId: record.deviceId, configuration: configuration)
        let productionConfiguration = LicenseConfiguration(activationURL: configuration.activationURL, publicKeyBase64: configuration.publicKeyBase64, environment: "production")
        let productionToken = try token(environment: "production")
        _ = try LicenseVerifier.verify(productionToken, deviceId: record.deviceId, configuration: productionConfiguration)
        rejects(valid, configuration: productionConfiguration)
        let otherKeyConfiguration = LicenseConfiguration(activationURL: configuration.activationURL, publicKeyBase64: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString(), environment: "production")
        rejects(productionToken, configuration: otherKeyConfiguration)
        rejects(try token(device: String(repeating: "0", count: 64)))
        rejects(try token(environment: "production"))
        rejects(try token(version: 2))
        rejects(try token(seats: 2))
        rejects(try token(product: "other"))
        let components = valid.split(separator: ".")
        rejects(encode(Data("{\"product\":\"aotia\"}".utf8)) + "." + components[1])
        rejects(String(components[0]) + "." + encode(Data(repeating: 0, count: 64)))
        rejects(valid, configuration: LicenseConfiguration(activationURL: configuration.activationURL, publicKeyBase64: "", environment: "sandbox"))
        precondition(record.deviceId.count == 64, "Device binding must expose a hash rather than the stored UUID")
        precondition(tryResult { try record.trialDaysRemaining(now: start) } == 30)
        precondition(tryResult { try record.trialDaysRemaining(now: start + 29 * 86_400) } == 1)
        precondition(tryResult { try record.trialDaysRemaining(now: start + 30 * 86_400) } == 0, "The exact 30-day boundary must stop access")
        precondition(tryResult { try record.trialDaysRemaining(now: start + 15 * 86_400) } == 15, "Existing trial dates must gain the longer allowance without restarting the trial")
        var advanced = record
        advanced.lastSeen += 86_400
        do { _ = try advanced.trialDaysRemaining(now: start); fatalError("Clock rollback extended the trial") } catch {}
        precondition(tryResult { try advanced.trialDaysRemaining(now: advanced.lastSeen - 300) } > 0)
        let storage = MemoryStorage()
        var clock = Date(timeIntervalSince1970: start)
        let manager = LicenseManager(storage: storage, configuration: configuration, now: { clock })
        precondition(manager.refreshAccess())
        let original = try JSONDecoder().decode(LicenseRecord.self, from: storage.data!)
        clock = Date(timeIntervalSince1970: start + 30 * 86_400)
        precondition(!manager.refreshAccess())
        await manager.activate(code: "")
        precondition(!manager.refreshAccess(), "A failed activation must not reset the expired trial")
        let relaunched = LicenseManager(storage: storage, configuration: configuration, now: { clock })
        precondition(!relaunched.refreshAccess(), "Relaunch must not reset an expired trial")
        let persisted = try JSONDecoder().decode(LicenseRecord.self, from: storage.data!)
        precondition(persisted.firstSeen == original.firstSeen && persisted.deviceUUID == original.deviceUUID, "Reusing the durable record must preserve both trial start and device binding")
        var licensed = record
        licensed.license = valid
        storage.data = try JSONEncoder().encode(licensed)
        let offline = LicenseManager(storage: storage, configuration: configuration, now: { clock })
        precondition(offline.refreshAccess() && offline.isLicensed, "A verified perpetual license must work offline after trial expiry")
        await offline.activate(code: "")
        precondition(offline.refreshAccess() && offline.isLicensed, "A failed reactivation must preserve a valid offline license")
        let sandboxRecord = storage.data
        let productionWithSandboxLicense = LicenseManager(storage: storage, configuration: productionConfiguration, now: { clock })
        precondition(!productionWithSandboxLicense.refreshAccess() && !productionWithSandboxLicense.isLicensed,
                     "A cached sandbox license must not grant production access, even with the same signing key")
        precondition(storage.data == sandboxRecord, "Rejecting a sandbox license must preserve the existing trial and device record")
        licensed.license = productionToken
        storage.data = try JSONEncoder().encode(licensed)
        let productionOffline = LicenseManager(storage: storage, configuration: productionConfiguration, now: { clock })
        precondition(productionOffline.refreshAccess() && productionOffline.isLicensed, "A verified production license must work offline after trial expiry")
        let sandboxWithProductionLicense = LicenseManager(storage: storage, configuration: configuration, now: { clock })
        precondition(!sandboxWithProductionLicense.refreshAccess() && !sandboxWithProductionLicense.isLicensed,
                     "The sandbox must never accept a cached production entitlement")
        licensed.license = "forged.invalid"
        storage.data = try JSONEncoder().encode(licensed)
        let forged = LicenseManager(storage: storage, configuration: configuration, now: { clock })
        precondition(!forged.refreshAccess(), "Cached licenses must be verified on launch")
        storage.fails = true
        let inaccessible = LicenseManager(storage: storage, configuration: configuration, now: { clock })
        precondition(!inaccessible.refreshAccess(), "Keychain errors must fail closed")
        storage.fails = false
        storage.data = Data("corrupt".utf8)
        let corrupt = LicenseManager(storage: storage, configuration: configuration, now: { clock })
        precondition(!corrupt.refreshAccess(), "Corrupt records must not create a fresh trial")
        precondition(storage.data == Data("corrupt".utf8))
        print("License tests passed (Node backend → CryptoKit wire integration, signature, device/environment binding, offline entitlement, trial expiry, rollback, durable state, fail-closed storage).")
    }
}
