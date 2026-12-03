import Foundation

struct LicenseConfiguration: Sendable {
    static let current = LicenseConfiguration(
        activationURL: URL(string: "https://jo5md32up2.execute-api.us-west-2.amazonaws.com/licenses/activate")!,
        publicKeyBase64: "rCPq6HX9VNmLFKsvH0zMmcNut6BGPoRqanKrUgVOuhc=",
        environment: "production",
        checkoutURL: URL(string: "https://jo5md32up2.execute-api.us-west-2.amazonaws.com/checkout")!,
        recoveryURL: URL(string: "https://jo5md32up2.execute-api.us-west-2.amazonaws.com/licenses/recovery")!
    )
    let activationURL: URL
    let publicKeyBase64: String
    let environment: String
    let checkoutURL: URL?
    let recoveryURL: URL?

    init(activationURL: URL, publicKeyBase64: String, environment: String, checkoutURL: URL? = nil, recoveryURL: URL? = nil) {
        self.activationURL = activationURL
        self.publicKeyBase64 = publicKeyBase64
        self.environment = environment
        self.checkoutURL = checkoutURL
        self.recoveryURL = recoveryURL
    }
}
