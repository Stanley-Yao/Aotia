import Foundation

struct RecoveryChallenge: Decodable, Sendable {
    let recoveryId: String
    let expiresInSeconds: Int
    let resendAfterSeconds: Int
    let environment: String
}

struct RecoveryPurchase: Decodable, Identifiable, Sendable {
    let licenseId: String
    let purchasedAt: Int64
    let requiresTransfer: Bool
    var id: String { licenseId }
}

struct RecoveryVerification: Decodable, Sendable {
    let recoveryToken: String
    let purchases: [RecoveryPurchase]
    let environment: String
}

struct RecoveryCompletion: Decodable, Sendable {
    let license: String
    let environment: String
}

private struct RecoveryErrorResponse: Decodable { let error: String }

enum RecoveryFailure: Error {
    case unavailable, invalidVerification, rateLimited, transferConfirmation, transferCooldown

    func message(chinese: Bool) -> String {
        switch self {
        case .unavailable: return chinese ? "恢复暂时不可用，请检查网络后重试，或联系 info@nvapp.ai。" : "Recovery is unavailable. Check your connection and retry, or contact info@nvapp.ai."
        case .invalidVerification: return chinese ? "验证码无效、已过期或没有可恢复的购买记录。请重新获取验证码。" : "The code is invalid, expired, or no eligible purchase is available. Request a new code."
        case .rateLimited: return chinese ? "请求过于频繁，请稍后再试。" : "Too many requests. Please try again later."
        case .transferConfirmation: return chinese ? "请确认停止使用旧 Mac 后再换机。" : "Confirm that you will stop using Aotia on your old Mac."
        case .transferCooldown: return chinese ? "换机后需等待 24 小时才能再次换机。原机仍可恢复。" : "Wait 24 hours between transfers. You can still restore on the currently bound Mac."
        }
    }
}

private final class RecoveryRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct LicenseRecoveryClient: Sendable {
    private static let secureSession = URLSession(configuration: .ephemeral, delegate: RecoveryRedirectDelegate(), delegateQueue: nil)
    let configuration: LicenseConfiguration
    let session: URLSession

    init(configuration: LicenseConfiguration = .current, session: URLSession = LicenseRecoveryClient.secureSession) {
        self.configuration = configuration
        self.session = session
    }

    func request(email: String, deviceId: String, locale: String, requestId: UUID) async throws -> RecoveryChallenge {
        let result: RecoveryChallenge = try await post("request", body: ["email": email, "deviceId": deviceId, "locale": locale, "requestId": requestId.uuidString.lowercased()])
        guard result.environment == configuration.environment, Self.opaque(result.recoveryId),
              (1...600).contains(result.expiresInSeconds), (1...3600).contains(result.resendAfterSeconds) else { throw RecoveryFailure.unavailable }
        return result
    }

    func verify(recoveryId: String, deviceId: String, otp: String) async throws -> RecoveryVerification {
        let result: RecoveryVerification = try await post("verify", body: ["recoveryId": recoveryId, "deviceId": deviceId, "otp": otp])
        guard result.environment == configuration.environment, Self.opaque(result.recoveryToken),
              !result.purchases.isEmpty, result.purchases.count <= 100,
              Set(result.purchases.map(\.licenseId)).count == result.purchases.count,
              result.purchases.allSatisfy({ !$0.licenseId.isEmpty && $0.licenseId.count <= 128 && $0.purchasedAt > 0 }) else { throw RecoveryFailure.unavailable }
        return result
    }

    func complete(recoveryToken: String, licenseId: String, deviceId: String, acknowledgeTransfer: Bool) async throws -> String {
        struct Body: Encodable { let recoveryToken: String; let licenseId: String; let deviceId: String; let acknowledgeTransfer: Bool }
        let result: RecoveryCompletion = try await post("complete", body: Body(recoveryToken: recoveryToken, licenseId: licenseId, deviceId: deviceId, acknowledgeTransfer: acknowledgeTransfer))
        guard result.environment == configuration.environment, !result.license.isEmpty, result.license.count <= 16_384 else { throw RecoveryFailure.unavailable }
        return result.license
    }

    private func post<Body: Encodable, Result: Decodable>(_ action: String, body: Body) async throws -> Result {
        guard let base = configuration.recoveryURL, base.scheme == "https", base.host != nil,
              base.user == nil, base.password == nil, base.query == nil, base.fragment == nil,
              base.port == nil || base.port == 443, ["sandbox", "production"].contains(configuration.environment) else { throw RecoveryFailure.unavailable }
        let endpoint = base.appendingPathComponent(action)
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url == endpoint, data.count <= 65_536 else { throw RecoveryFailure.unavailable }
        if http.statusCode != 200 {
            let code = (try? JSONDecoder().decode(RecoveryErrorResponse.self, from: data))?.error
            if code == "transfer_confirmation_required" { throw RecoveryFailure.transferConfirmation }
            if code == "transfer_rate_limited" { throw RecoveryFailure.transferCooldown }
            if http.statusCode == 429 { throw RecoveryFailure.rateLimited }
            if [400, 401, 403, 409, 410].contains(http.statusCode) { throw RecoveryFailure.invalidVerification }
            throw RecoveryFailure.unavailable
        }
        guard let result = try? JSONDecoder().decode(Result.self, from: data) else { throw RecoveryFailure.unavailable }
        try Task.checkCancellation()
        return result
    }

    private static func opaque(_ value: String) -> Bool {
        value.count == 64 && value.allSatisfy { "0123456789abcdef".contains($0) }
    }
}
