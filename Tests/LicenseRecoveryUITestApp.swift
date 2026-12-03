import SwiftUI

// This standalone harness never accesses the user's Keychain or installed Aotia preferences.
private final class RecoveryPreviewStorage: LicenseStorage {
    var data: Data?
    init() {
        let record = LicenseRecord(deviceUUID: "D3B69F71-510B-4BFE-8DA7-9616DA4C3572", firstSeen: 1_700_000_000, lastSeen: 1_700_000_000)
        data = try? JSONEncoder().encode(record)
    }
    func read() throws -> Data? { data }
    func write(_ data: Data) throws { self.data = data }
}

@main struct LicenseRecoveryUITestApp: App {
    @StateObject private var licensing = LicenseManager(storage: RecoveryPreviewStorage())
    var body: some Scene {
        WindowGroup("Aotia recovery test — isolated memory storage") {
            LicenseRecoveryView(licensing: licensing, chinese: false)
        }
        .windowResizability(.contentSize)
    }
}
