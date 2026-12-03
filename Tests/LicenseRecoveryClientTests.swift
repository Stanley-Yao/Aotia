import Foundation

private final class RecoveryProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var request: URLRequest?
    nonisolated(unsafe) static var sentBody = Data()
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = Data()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.request = request
        if let body = request.httpBody { Self.sentBody = body }
        else if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
            Self.sentBody = data
        }

        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct LicenseRecoveryClientTests {
    static func main() async throws {
        let endpoint = URL(string: "https://example.invalid/licenses/recovery")!
        let config = LicenseConfiguration(activationURL: endpoint, publicKeyBase64: "", environment: "sandbox", recoveryURL: endpoint)
        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.protocolClasses = [RecoveryProtocol.self]
        let session = URLSession(configuration: sessionConfig)
        defer { session.invalidateAndCancel() }
        let client = LicenseRecoveryClient(configuration: config, session: session)
        let opaque = String(repeating: "a", count: 64)
        let device = String(repeating: "b", count: 64)
        func reply(_ body: [String: Any], status: Int = 200) throws {
            RecoveryProtocol.status = status
            RecoveryProtocol.body = try JSONSerialization.data(withJSONObject: body)
        }
        func rejects(_ operation: () async throws -> Void) async {
            do { try await operation(); fatalError("Unsafe recovery accepted") } catch {}
        }
        let requestID = UUID()
        try reply(["recoveryId": opaque, "expiresInSeconds": 600, "resendAfterSeconds": 60, "environment": "sandbox"])
        _ = try await client.request(email: "buyer@example.invalid", deviceId: device, locale: "en", requestId: requestID)
        precondition(RecoveryProtocol.request?.url == endpoint.appendingPathComponent("request"))
        precondition(RecoveryProtocol.request?.httpShouldHandleCookies == false)
        let body = try JSONSerialization.jsonObject(with: RecoveryProtocol.sentBody) as! [String: String]
        precondition(body == ["email": "buyer@example.invalid", "deviceId": device, "locale": "en", "requestId": requestID.uuidString.lowercased()], "Recovery must send the hashed device and request identity, never raw UUID, trial dates or cached license")
        _ = try await client.request(email: "buyer@example.invalid", deviceId: device, locale: "en", requestId: requestID)
        let retriedBody = try JSONSerialization.jsonObject(with: RecoveryProtocol.sentBody) as! [String: String]
        precondition(retriedBody == body, "Ambiguous request retries must preserve the challenge identity")
        try reply(["recoveryId": opaque, "expiresInSeconds": 600, "resendAfterSeconds": 60, "environment": "production"])
        await rejects { _ = try await client.request(email: "buyer@example.invalid", deviceId: device, locale: "en", requestId: requestID) }
        try reply(["recoveryToken": opaque, "purchases": [["licenseId": "aot_fixture", "purchasedAt": 1800000000, "requiresTransfer": true]], "environment": "sandbox"])
        let verified = try await client.verify(recoveryId: opaque, deviceId: device, otp: "123456")
        precondition(verified.purchases[0].requiresTransfer, "The UI must require transfer acknowledgement when the server identifies a different binding")
        try reply(["recoveryToken": opaque, "purchases": [], "environment": "sandbox"])
        await rejects { _ = try await client.verify(recoveryId: opaque, deviceId: device, otp: "123456") }
        try reply(["license": "signed.fixture", "environment": "sandbox"])
        _ = try await client.complete(recoveryToken: opaque, licenseId: "aot_fixture", deviceId: device, acknowledgeTransfer: true)
        let completion = try JSONSerialization.jsonObject(with: RecoveryProtocol.sentBody) as! [String: Any]
        precondition(completion["acknowledgeTransfer"] as? Bool == true && completion["licenseId"] as? String == "aot_fixture", "Restoration must submit the explicitly chosen purchase and transfer consent")
        try reply(["error": "transfer_rate_limited"], status: 409)
        do { _ = try await client.complete(recoveryToken: opaque, licenseId: "aot_fixture", deviceId: device, acknowledgeTransfer: true); fatalError("Cooldown ignored") }
        catch RecoveryFailure.transferCooldown {} catch { fatalError("Cooldown must explain the transfer policy") }
        try reply(["license": "signed.fixture", "environment": "production"])
        await rejects { _ = try await client.complete(recoveryToken: opaque, licenseId: "aot_fixture", deviceId: device, acknowledgeTransfer: true) }
        let production = LicenseRecoveryClient(configuration: LicenseConfiguration(activationURL: endpoint, publicKeyBase64: "", environment: "production", recoveryURL: endpoint), session: session)
        for environment in ["production", "sandbox"] {
            try reply(["recoveryId": opaque, "expiresInSeconds": 600, "resendAfterSeconds": 60, "environment": environment])
            if environment == "production" {
                _ = try await production.request(email: "buyer@example.invalid", deviceId: device, locale: "en", requestId: requestID)
            } else {
                await rejects { _ = try await production.request(email: "buyer@example.invalid", deviceId: device, locale: "en", requestId: requestID) }
            }
            try reply(["recoveryToken": opaque, "purchases": [["licenseId": "aot_fixture", "purchasedAt": 1800000000, "requiresTransfer": false]], "environment": environment])
            if environment == "production" {
                _ = try await production.verify(recoveryId: opaque, deviceId: device, otp: "123456")
            } else {
                await rejects { _ = try await production.verify(recoveryId: opaque, deviceId: device, otp: "123456") }
            }
            try reply(["license": "signed.fixture", "environment": environment])
            if environment == "production" {
                _ = try await production.complete(recoveryToken: opaque, licenseId: "aot_fixture", deviceId: device, acknowledgeTransfer: false)
            } else {
                await rejects { _ = try await production.complete(recoveryToken: opaque, licenseId: "aot_fixture", deviceId: device, acknowledgeTransfer: false) }
            }
        }
        RecoveryProtocol.request = nil
        let unsafe = LicenseRecoveryClient(configuration: LicenseConfiguration(activationURL: endpoint, publicKeyBase64: "", environment: "sandbox", recoveryURL: URL(string: "http://example.invalid/recovery")!), session: session)
        await rejects { _ = try await unsafe.request(email: "buyer@example.invalid", deviceId: device, locale: "en", requestId: requestID) }
        precondition(RecoveryProtocol.request == nil, "Email and OTP must never be sent over plaintext HTTP")
        print("Recovery client tests passed (request privacy/idempotency, environment isolation, explicit purchase/transfer consent, cooldown and HTTPS).")
    }
}
