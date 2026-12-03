import SwiftUI

struct LicenseSettingsView: View {
    @ObservedObject var licensing: LicenseManager
    @AppStorage("interfaceLanguage") private var interfaceLanguage = "zh-Hans"
    @Environment(\.openURL) private var openURL
    @State private var activationCode = ""
    @State private var showingRecovery = false
    @FocusState private var activationCodeFocused: Bool
    @State private var openingCheckout = false
    @State private var checkoutRequestId = UUID()
    @State private var checkoutError = ""
    @State private var checkoutLocale: String?

    private var chinese: Bool { AppLocalization.resolvedCode(interfaceLanguage).hasPrefix("zh") }
    private var configuration: LicenseConfiguration { licensing.recoveryConfiguration }

    nonisolated static func copy(environment: String, chinese: Bool) -> (activated: String, purchase: String, activationNotice: String?, paymentNotice: String) {
        if environment == "production" {
            return (
                chinese ? "已激活 · 永久许可证" : "Activated · Lifetime license",
                chinese ? "购买永久许可证" : "Buy a lifetime license",
                nil,
                chinese ? "一次性付款。最终价格以 Stripe Checkout 付款页为准。" : "One-time payment. The final price is shown in Stripe Checkout."
            )
        }
        return (
            chinese ? "已激活 · 沙盒测试授权" : "Activated · Sandbox test license",
            chinese ? "测试购买 · Stripe" : "Test purchase · Stripe",
            chinese ? "沙盒测试模式：当前激活仅用于测试。" : "Sandbox mode: activation is currently for testing.",
            chinese ? "沙盒测试不真实扣款，仅向已批准的测试邮箱发送激活码。" : "Sandbox: no real charge. Activation emails are sent only to approved test addresses."
        )
    }

    var body: some View {
        let copy = Self.copy(environment: configuration.environment, chinese: chinese)
        Section {
            if licensing.isLicensed {
                Label(copy.activated, systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            } else {
                Text(chinese ? "\(LicenseRecord.trialDurationDays) 天免费试用 · 剩余 \(licensing.trialDaysRemaining) 天" : "\(LicenseRecord.trialDurationDays)-day free trial · \(licensing.trialDaysRemaining) days remaining")
            }
            if let notice = copy.activationNotice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(chinese ? "激活码" : "Activation code")
                    .font(.subheadline.weight(.semibold))
                TextField("", text: $activationCode,
                          prompt: Text("AOTIA-XXXXXXXX-XXXXXXXX-XXXXXXXX-XXXXXXXX"), axis: .vertical)
                    .font(.body.monospaced())
                    .lineLimit(1...2)
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.leading)
                    .environment(\.layoutDirection, .leftToRight)
                    .focused($activationCodeFocused)
                    .accessibilityLabel(chinese ? "激活码" : "Activation code")
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(activationCodeFocused ? Color.accentColor.opacity(0.65) : Color.secondary.opacity(0.2), lineWidth: activationCodeFocused ? 2 : 1)
                    }
                    .disabled(licensing.isActivating)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button(chinese ? "激活授权" : "Activate license") {
                    Task {
                        await licensing.activate(code: activationCode)
                        if licensing.isLicensed { activationCode = "" }
                    }
                }.disabled(licensing.isActivating || licensing.isRecovering || activationCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || openingCheckout)
                if licensing.isActivating { ProgressView().controlSize(.small) }
                Spacer()
                Button(openingCheckout ? (chinese ? "正在打开付款页…" : "Opening checkout…") : copy.purchase) {
                    beginCheckout()
                }.disabled(openingCheckout || licensing.isActivating || licensing.isRecovering || configuration.checkoutURL == nil)
                if openingCheckout { ProgressView().controlSize(.small) }
            }
            Text(chinese ? "浏览器付款 → 查收激活码邮件 → 返回此处激活。无需注册账号。" : "Pay in your browser → receive your activation code by email → activate here. No account needed.")
                .font(.caption).foregroundStyle(.secondary)
            Text(copy.paymentNotice)
                .font(.caption).foregroundStyle(.secondary)
            if !checkoutError.isEmpty {
                Text(checkoutError).font(.caption).foregroundStyle(.red)
            }
            if let failure = licensing.failure {
                Text(failure.message(chinese: chinese)).font(.caption).foregroundStyle(.red)
            }
            Button(chinese ? "恢复购买 / 更换 Mac…" : "Restore purchase / Move to another Mac…") { showingRecovery = true }
                .disabled(licensing.isActivating || openingCheckout || licensing.recoveryConfiguration.recoveryURL == nil)
                .sheet(isPresented: $showingRecovery) { LicenseRecoveryView(licensing: licensing, chinese: chinese) }
            Text(chinese ? "授权绑定此 Mac。激活需要联网，之后可离线使用；无需账号。" : "The license is bound to this Mac. Activate online, then use offline; no account required.")
                .font(.caption).foregroundStyle(.secondary)
        } header: { Text(chinese ? "授权与试用" : "License and trial") }
        .onAppear { licensing.refreshAccess() }
    }

    private func beginCheckout() {
        guard !openingCheckout else { return }
        let locale = chinese ? "zh" : "en"
        if checkoutLocale != locale { checkoutRequestId = UUID(); checkoutLocale = locale }
        openingCheckout = true
        checkoutError = ""
        Task { @MainActor in
            do {
                let url = try await CheckoutClient(configuration: configuration).createSession(locale: locale, requestId: checkoutRequestId)
                openURL(url) { accepted in
                    openingCheckout = false
                    if accepted { checkoutRequestId = UUID() }
                    else { checkoutError = chinese ? "无法打开浏览器，请检查默认浏览器后重试。" : "Could not open your browser. Check your default browser and retry." }
                }
            } catch {
                openingCheckout = false
                checkoutError = chinese ? "暂时无法打开付款页，请检查网络后重试，或联系 info@nvapp.ai。" : "Checkout is unavailable. Check your connection and retry, or contact info@nvapp.ai."
            }
        }
    }
}
