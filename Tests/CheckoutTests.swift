import Foundation

private final class CheckoutProtocol: URLProtocol, @unchecked Sendable {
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

@main struct CheckoutTests {
    static func main() async throws {
        let endpoint = URL(string: "https://example.invalid/checkout")!
        let configuration = LicenseConfiguration(activationURL: URL(string: "https://example.invalid/licenses/activate")!, publicKeyBase64: "", environment: "sandbox", checkoutURL: endpoint)
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [CheckoutProtocol.self]
        let session = URLSession(configuration: sessionConfiguration)
        defer { session.invalidateAndCancel() }
        let client = CheckoutClient(configuration: configuration, session: session)
        let requestId = UUID()
        func reply(_ url: String, environment: String = "sandbox") throws {
            CheckoutProtocol.status = 200
            CheckoutProtocol.body = try JSONSerialization.data(withJSONObject: ["url": url, "environment": environment])
        }
        func rejects(_ operation: () async throws -> URL) async {
            do { _ = try await operation(); fatalError("Unsafe checkout must be rejected") } catch {}
        }
        try reply("https://checkout.stripe.com/c/pay/cs_test_fixture")
        let opened = try await client.createSession(locale: "zh", requestId: requestId)
        precondition(opened.host == "checkout.stripe.com")
        let request = CheckoutProtocol.request!
        precondition(request.url == endpoint && request.httpMethod == "POST")
        precondition(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        precondition(!request.httpShouldHandleCookies && request.timeoutInterval == 30)
        let body = try JSONSerialization.jsonObject(with: CheckoutProtocol.sentBody) as! [String: String]
        precondition(body == ["locale": "zh", "requestId": requestId.uuidString.lowercased()], "Checkout must send only locale and retry identity, never device identity, license or price")
        _ = try await client.createSession(locale: "zh", requestId: requestId)
        let retry = try JSONSerialization.jsonObject(with: CheckoutProtocol.sentBody) as! [String: String]
        precondition(retry == body, "Retrying the same purchase attempt must preserve server idempotency")
        for url in ["http://checkout.stripe.com/c/pay/test", "https://checkout.stripe.com.evil.invalid/c/pay/test", "https://user:secret@checkout.stripe.com/c/pay/test", "https://checkout.stripe.com:444/c/pay/test", "https://example.invalid", "javascript:alert(1)", "https://checkout.stripe.com/"] {
            try reply(url)
            await rejects { try await client.createSession(locale: "en", requestId: requestId) }
        }
        try reply("https://checkout.stripe.com/c/pay/test", environment: "production")
        await rejects { try await client.createSession(locale: "en", requestId: requestId) }
        let production = CheckoutClient(configuration: LicenseConfiguration(activationURL: configuration.activationURL, publicKeyBase64: "", environment: "production", checkoutURL: endpoint), session: session)
        try reply("https://checkout.stripe.com/c/pay/cs_live_fixture", environment: "production")
        let liveCheckout = try await production.createSession(locale: "en", requestId: requestId)
        precondition(liveCheckout.path == "/c/pay/cs_live_fixture", "A production purchase must open the live payment session")
        try reply("https://checkout.stripe.com/f/pay/cs_live_fixture", environment: "production")
        let liveRedirectCheckout = try await production.createSession(locale: "en", requestId: requestId)
        precondition(liveRedirectCheckout.path == "/f/pay/cs_live_fixture", "The native purchase must accept the alternate hosted path returned by the live Stripe API")
        try reply("https://checkout.stripe.com/f/pay/cs_test_fixture")
        let sandboxRedirectCheckout = try await client.createSession(locale: "en", requestId: requestId)
        precondition(sandboxRedirectCheckout.path == "/f/pay/cs_test_fixture", "The alternate hosted path must also work for sandbox purchases")
        try reply("https://checkout.stripe.com/g/pay/cs_live_fixture", environment: "production")
        let liveRotatedCheckout = try await production.createSession(locale: "en", requestId: requestId)
        precondition(liveRotatedCheckout.path == "/g/pay/cs_live_fixture", "Stripe's rotating single-letter route must not prevent a live purchase")
        try reply("https://checkout.stripe.com/g/pay/cs_test_fixture")
        let sandboxRotatedCheckout = try await client.createSession(locale: "en", requestId: requestId)
        precondition(sandboxRotatedCheckout.path == "/g/pay/cs_test_fixture", "The rotating route must preserve sandbox purchase support")
        try reply("https://checkout.stripe.com/z/pay/cs_live_fixture", environment: "production")
        let futureCheckout = try await production.createSession(locale: "en", requestId: requestId)
        precondition(futureCheckout.path == "/z/pay/cs_live_fixture", "Another single lowercase route must not require a new app release when Stripe rotates its hosted checkout")
        try reply("https://checkout.stripe.com/g/pay/cs_test_fixture", environment: "production")
        await rejects { try await production.createSession(locale: "en", requestId: requestId) }
        try reply("https://checkout.stripe.com/g/pay/cs_live_fixture")
        await rejects { try await client.createSession(locale: "en", requestId: requestId) }
        try reply("https://checkout.stripe.com/f/pay/cs_test_fixture", environment: "production")
        await rejects { try await production.createSession(locale: "en", requestId: requestId) }
        try reply("https://checkout.stripe.com/f/pay/cs_live_fixture")
        await rejects { try await client.createSession(locale: "en", requestId: requestId) }
        for url in ["https://checkout.stripe.com/gg/pay/cs_live_fixture", "https://checkout.stripe.com/G/pay/cs_live_fixture", "https://checkout.stripe.com/1/pay/cs_live_fixture", "https://checkout.stripe.com/f/pay/cs_live_", "https://checkout.stripe.com/f/pay/cs_live_fixture/extra", "https://checkout.stripe.com.evil.invalid/f/pay/cs_live_fixture", "http://checkout.stripe.com/f/pay/cs_live_fixture", "https://user:secret@checkout.stripe.com/f/pay/cs_live_fixture", "https://checkout.stripe.com:444/f/pay/cs_live_fixture"] {
            try reply(url, environment: "production")
            await rejects { try await production.createSession(locale: "en", requestId: requestId) }
        }
        try reply("https://checkout.stripe.com/c/pay/cs_test_fixture", environment: "production")
        await rejects { try await production.createSession(locale: "en", requestId: requestId) }
        try reply("https://checkout.stripe.com/c/pay/cs_live_fixture")
        await rejects { try await client.createSession(locale: "en", requestId: requestId) }
        try reply("https://checkout.stripe.com/c/pay/cs_live_fixture")
        await rejects { try await production.createSession(locale: "en", requestId: requestId) }
        CheckoutProtocol.status = 503
        await rejects { try await client.createSession(locale: "en", requestId: requestId) }
        CheckoutProtocol.status = 200
        CheckoutProtocol.body = Data("not json".utf8)
        await rejects { try await client.createSession(locale: "en", requestId: requestId) }
        CheckoutProtocol.request = nil
        await rejects { try await client.createSession(locale: "fr", requestId: requestId) }
        precondition(CheckoutProtocol.request == nil, "Unsupported request locale must fail before networking")
        let unconfigured = CheckoutClient(configuration: LicenseConfiguration(activationURL: endpoint, publicKeyBase64: "", environment: "sandbox"), session: session)
        await rejects { try await unconfigured.createSession(locale: "en", requestId: requestId) }
        precondition(CheckoutProtocol.request == nil, "An unconfigured purchase entry must not contact the activation endpoint")
        print("PASS: hosted checkout request privacy, retry identity, trusted HTTPS destination, environment isolation and error paths")
    }
}
