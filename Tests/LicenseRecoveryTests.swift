import Foundation
import CryptoKit

private final class RecoveryMemoryStorage: LicenseStorage {
    var data: Data?
    var fails = false
    func read() throws -> Data? { data }
    func write(_ data: Data) throws { if fails { throw LicenseFailure.storage }; self.data = data }
}

@main struct LicenseRecoveryTests {
    @MainActor static func main() async throws {
        let key = Curve25519.Signing.PrivateKey()
        let config = LicenseConfiguration(activationURL: URL(string: "https://example.invalid/activate")!, publicKeyBase64: key.publicKey.rawRepresentation.base64EncodedString(), environment: "sandbox")
        let storage = RecoveryMemoryStorage()
        let start = 1_800_000_000.0
        let original = LicenseRecord(deviceUUID: UUID().uuidString, firstSeen: start, lastSeen: start)
        storage.data = try JSONEncoder().encode(original)
        let manager = LicenseManager(storage: storage, configuration: config, now: { Date(timeIntervalSince1970: start + 40 * 86_400) })
        func token(device: String? = nil, environment: String = "sandbox", licenseID: String = "recovered") throws -> String {
            let payload = LicensePayload(v: 1, product: "aotia", licenseId: licenseID, deviceId: device ?? original.deviceId, seats: 1, issuedAt: Int64(start), environment: environment)
            let data = try JSONEncoder().encode(payload)
            func encode(_ data: Data) -> String { data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
            return encode(data) + "." + encode(try key.signature(for: data))
        }
        let stale = try manager.beginRecovery()
        manager.cancelRecovery(stale)
        let current = try manager.beginRecovery()
        let before = storage.data
        do { try manager.installRecoveredLicense(try token(), operation: stale); fatalError("Cancelled response overwrote state") } catch {}
        precondition(storage.data == before && manager.isRecovering, "A stale completion must not end a newer recovery")
        for invalid in [try token(device: String(repeating: "0", count: 64)), try token(environment: "production"), "forged.invalid"] {
            do { try manager.installRecoveredLicense(invalid, operation: current); fatalError("Untrusted license accepted") } catch {}
            precondition(storage.data == before && !manager.isLicensed, "Invalid recovery must preserve the expired record")
        }
        storage.fails = true
        do { try manager.installRecoveredLicense(try token(), operation: current); fatalError("Failed storage reported success") } catch {}
        precondition(storage.data == before && !manager.isLicensed, "A failed Keychain write must not grant an unpersisted entitlement")
        storage.fails = false
        try manager.installRecoveredLicense(try token(), operation: current)
        let recovered = try JSONDecoder().decode(LicenseRecord.self, from: storage.data!)
        precondition(manager.isLicensed && !manager.isRecovering)
        precondition(recovered.deviceUUID == original.deviceUUID && recovered.firstSeen == original.firstSeen, "Recovery must preserve device and original trial start")
        let beforeCancellation = storage.data
        let cancelledOperation = try manager.beginRecovery()
        let cancelledTask = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            do { try manager.installRecoveredLicense(try token(licenseID: "cancelled"), operation: cancelledOperation); fatalError("Cancelled task installed a response") } catch {}
        }
        await cancelledTask.value
        manager.cancelRecovery(cancelledOperation)
        precondition(storage.data == beforeCancellation, "Task cancellation must not replace the active paid entitlement")
        let paidData = storage.data
        do { try manager.installRecoveredLicense(try token(licenseID: "late"), operation: current); fatalError("Completed operation accepted replay") } catch {}
        precondition(storage.data == paidData && manager.isLicensed, "A late response must not overwrite a perpetual paid license")
        let another = try manager.beginRecovery()
        manager.cancelRecovery(another)
        precondition(manager.refreshAccess(), "Cancelling recovery must retain perpetual offline access")
        print("Recovery persistence tests passed (cancel/stale responses, trust boundaries, storage failure, durable trial/device, offline access).")
    }
}
