import Foundation

@main struct LicenseSettingsCopyTests {
    static func main() {
        for chinese in [false, true] {
            let production = LicenseSettingsView.copy(environment: "production", chinese: chinese)
            precondition(production.purchase == (chinese ? "购买永久许可证" : "Buy a lifetime license"), "Live checkout must be presented as a paid lifetime purchase")
            precondition(production.activationNotice == nil, "Production activation must not be described as a sandbox test")
            let productionText = [production.activated, production.purchase, production.paymentNotice].joined(separator: " ").lowercased()
            for misleading in ["sandbox", "test", "no real charge", "沙盒", "测试", "不真实扣款"] {
                precondition(!productionText.contains(misleading), "A customer opening live checkout must never receive a false promise of test mode or no charge")
            }
            precondition(production.paymentNotice.contains(chinese ? "一次性付款" : "One-time payment"), "The native purchase notice must explain that payment does not recur")
            precondition(production.paymentNotice.contains("Stripe Checkout"), "The final price must come from Checkout rather than an independent native price constant")
            let sandbox = LicenseSettingsView.copy(environment: "sandbox", chinese: chinese)
            precondition(sandbox.activationNotice != nil && sandbox.paymentNotice.contains(chinese ? "不真实扣款" : "no real charge"), "Sandbox users must retain the explicit test-payment warning")
            precondition(sandbox.purchase.contains(chinese ? "测试" : "Test"), "The sandbox button must not be confused with a real purchase")
        }
        print("PASS: production lifetime purchase and one-time payment copy, no misleading free/test claims, retained sandbox warnings in English and Chinese")
    }
}
