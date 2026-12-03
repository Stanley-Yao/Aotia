import Foundation

@main
struct UpdateConfigurationTests {
    static func main() {
        let key = Data(repeating: 7, count: 32).base64EncodedString()
        func valid(_ feed: String, _ publicKey: String = "") -> Bool {
            UpdateConfiguration(info: ["SUFeedURL": feed, "SUPublicEDKey": publicKey.isEmpty ? key : publicKey]) != nil
        }
        precondition(UpdateConfiguration(info: [:]) == nil, "Unconfigured local builds must never start an updater")
        precondition(!valid("http://updates.myapp.test/appcast.xml"), "Update metadata must use HTTPS")
        precondition(!valid("https://example.com/appcast.xml"), "Example feeds must not ship as production")
        for feed in ["https://EXAMPLE.COM/appcast.xml", "https://Updates.Example.Com/appcast.xml", "https://example.com./appcast.xml", "https://updates.example.com./appcast.xml"] {
            precondition(!valid(feed), "DNS case and terminal dot must not bypass placeholder feed rejection")
        }
        precondition(!valid("https://user:password@updates.myapp.test/appcast.xml"), "Do not embed update credentials in distributed URLs")
        precondition(!valid("https://updates.myapp.test/appcast.xml", "invalid"), "Require a usable signing public key")
        precondition(!valid("https://updates.myapp.test/appcast.xml", Data(repeating: 7, count: 31).base64EncodedString()), "Reject truncated signing keys")
        precondition(UpdateConfiguration(info: ["SUFeedURL": "https://updates.myapp.test/appcast.xml"]) == nil, "A feed without a trust key must remain disabled")
        precondition(valid("https://updates.myapp.test/appcast.xml"), "A trusted HTTPS feed can enable Sparkle")
        print("PASS: updates stay disabled without trusted HTTPS feed and complete Ed25519 public key")
    }
}
