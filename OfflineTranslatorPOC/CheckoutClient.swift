import Foundation

struct CheckoutClient {
    let configuration: LicenseConfiguration
    let session: URLSession

    init(configuration: LicenseConfiguration = .current, session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    func createSession(locale: String, requestId: UUID) async throws -> URL {
        guard let endpoint = configuration.checkoutURL, endpoint.scheme == "https",
              endpoint.host != nil, endpoint.user == nil, endpoint.password == nil,
              ["sandbox", "production"].contains(configuration.environment),
              ["en", "zh"].contains(locale) else { throw CheckoutFailure.unavailable }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(CheckoutRequest(locale: locale, requestId: requestId.uuidString.lowercased()))
        let (data, response) = try await session.data(for: request)
        let sessionPrefix = configuration.environment == "production" ? "cs_live_" : "cs_test_"
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == endpoint,
              let result = try? JSONDecoder().decode(CheckoutResponse.self, from: data),
              result.environment == configuration.environment,
              let url = URL(string: result.url), url.scheme == "https", url.host == "checkout.stripe.com",
              url.port == nil || url.port == 443, url.user == nil, url.password == nil,
              url.path.range(of: "^/[a-z]/pay/\(sessionPrefix)[A-Za-z0-9_]+$", options: .regularExpression) != nil else { throw CheckoutFailure.unavailable }
        return url
    }
}

private struct CheckoutRequest: Encodable {
    let locale: String
    let requestId: String
}

private struct CheckoutResponse: Decodable {
    let url: String
    let environment: String
}

enum CheckoutFailure: Error { case unavailable }
