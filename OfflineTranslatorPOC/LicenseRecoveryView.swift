import SwiftUI

struct LicenseRecoveryView: View {
    @ObservedObject var licensing: LicenseManager
    let chinese: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var otp = ""
    @State private var challenge: RecoveryChallenge?
    @State private var verification: RecoveryVerification?
    @State private var selectedLicenseId = ""
    @State private var acknowledgeTransfer = false
    @State private var requestId = UUID()
    @State private var operation: UUID?
    @State private var task: Task<Void, Never>?
    @State private var busy = false
    @State private var error = ""
    @State private var resendAt = Date.distantPast
    @State private var restored = false

    private var selectedPurchase: RecoveryPurchase? { verification?.purchases.first { $0.licenseId == selectedLicenseId } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(chinese ? "恢复购买 / 更换 Mac" : "Restore purchase / Move to another Mac").font(.title2.bold())
                Spacer()
                Button(chinese ? "关闭" : "Close") { close() }.keyboardShortcut(.cancelAction)
            }
            Text(chinese ? "使用购买时的邮箱验证身份。无需注册账号。" : "Verify the email used for your purchase. No account needed.")
                .foregroundStyle(.secondary)
            if restored {
                Label(chinese ? "授权已恢复，可永久离线使用。" : "License restored. You can use Aotia offline.", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            } else if let verification {
                Text(chinese ? "选择要恢复到此 Mac 的购买记录" : "Choose the purchase to restore on this Mac").font(.headline)
                Picker(chinese ? "购买记录" : "Purchase", selection: $selectedLicenseId) {
                    Text(chinese ? "请选择购买记录" : "Select a purchase").tag("")
                    ForEach(verification.purchases) { purchase in
                        Text("\(Date(timeIntervalSince1970: Double(purchase.purchasedAt)).formatted(date: .abbreviated, time: .omitted)) · \(purchase.licenseId.suffix(12))").tag(purchase.licenseId)
                    }
                }
                .disabled(busy)
                .onChange(of: selectedLicenseId) { acknowledgeTransfer = false }
                if selectedPurchase?.requiresTransfer == true {
                    Text(chinese ? "此授权目前绑定另一台 Mac。旧机保存的永久离线授权无法被远程立即撤销。" : "This license is bound to another Mac. Its saved perpetual offline license cannot be immediately revoked remotely.")
                        .font(.callout).foregroundStyle(.secondary)
                    Toggle(chinese ? "我确认停止在旧 Mac 上使用 Aotia" : "I confirm I will stop using Aotia on the old Mac", isOn: $acknowledgeTransfer)
                        .disabled(busy)
                }
                Button(chinese ? "恢复到此 Mac" : "Restore on this Mac") { complete() }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || selectedPurchase == nil || (selectedPurchase?.requiresTransfer == true && !acknowledgeTransfer))
                Button(chinese ? "重新开始" : "Start again") { startAgain() }.disabled(busy)
            } else if challenge != nil {
                Text(chinese ? "若此邮箱有可恢复的购买记录，你会收到 6 位验证码，10 分钟内有效。" : "If this email has an eligible purchase, you will receive a 6-digit code valid for 10 minutes.")
                TextField(chinese ? "6 位验证码" : "6-digit verification code", text: $otp)
                    .textFieldStyle(.roundedBorder).monospaced().environment(\.layoutDirection, .leftToRight)
                HStack {
                    Button(chinese ? "验证邮箱" : "Verify email") { verify() }.buttonStyle(.borderedProminent)
                        .disabled(busy || otp.count != 6 || !otp.allSatisfy({ $0.isASCII && $0.isNumber }))
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let remaining = max(0, Int(ceil(resendAt.timeIntervalSince(context.date))))
                        Button(remaining > 0 ? (chinese ? "\(remaining) 秒后重发" : "Resend in \(remaining)s") : (chinese ? "重新发送" : "Resend code")) { sendCode() }
                            .disabled(busy || remaining > 0)
                    }
                    Button(chinese ? "更改邮箱" : "Change email") { startAgain() }.disabled(busy)
                }
            } else {
                TextField(chinese ? "购买邮箱" : "Purchase email", text: $email).textFieldStyle(.roundedBorder)
                    .environment(\.layoutDirection, .leftToRight)
                    .onChange(of: email) { requestId = UUID() }
                Button(chinese ? "发送验证码" : "Send verification code") { sendCode() }.buttonStyle(.borderedProminent)
                    .disabled(busy || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if busy { HStack { ProgressView().controlSize(.small); Text(chinese ? "正在处理…" : "Working…").foregroundStyle(.secondary) } }
            if !error.isEmpty { Text(error).foregroundStyle(.red).font(.callout).textSelection(.enabled) }
            Text(chinese ? "沙盒测试模式。换机需联网，同一授权两次换机至少间隔 24 小时。" : "Sandbox test mode. Recovery needs internet. Allow 24 hours between transfers.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24).frame(width: 540).fixedSize(horizontal: false, vertical: true)
        .onDisappear { cancel() }
    }

    private func run(_ action: @escaping @MainActor (LicenseRecoveryClient, String, UUID) async throws -> Void) {
        guard !busy else { return }
        do {
            if operation == nil { operation = try licensing.beginRecovery() }
            guard let operationTicket = operation, let deviceId = licensing.recoveryDeviceId else { throw LicenseFailure.storage }
            busy = true; error = ""
            task = Task { @MainActor in
                defer { busy = false }
                do { try await action(LicenseRecoveryClient(configuration: licensing.recoveryConfiguration), deviceId, operationTicket) }
                catch is CancellationError { }
                catch let failure as RecoveryFailure { self.error = failure.message(chinese: chinese) }
                catch let failure as LicenseFailure { self.error = failure.message(chinese: chinese) }
                catch { self.error = RecoveryFailure.unavailable.message(chinese: chinese) }
            }
        } catch { self.error = LicenseFailure.storage.message(chinese: chinese) }
    }

    private func sendCode() {
        run { client, deviceId, _ in
            let response = try await client.request(email: email.trimmingCharacters(in: .whitespacesAndNewlines), deviceId: deviceId, locale: chinese ? "zh" : "en", requestId: requestId)
            try Task.checkCancellation()
            challenge = response; otp = ""; requestId = UUID()
            resendAt = Date().addingTimeInterval(Double(response.resendAfterSeconds))
        }
    }

    private func verify() {
        guard let challenge else { return }
        run { client, deviceId, _ in
            let response = try await client.verify(recoveryId: challenge.recoveryId, deviceId: deviceId, otp: otp)
            try Task.checkCancellation()
            verification = response; otp = ""
        }
    }

    private func complete() {
        guard let verification, let purchase = selectedPurchase else { return }
        run { client, deviceId, operation in
            let license = try await client.complete(recoveryToken: verification.recoveryToken, licenseId: purchase.licenseId, deviceId: deviceId, acknowledgeTransfer: acknowledgeTransfer)
            try licensing.installRecoveredLicense(license, operation: operation)
            restored = true
        }
    }

    private func startAgain() {
        guard !busy else { return }
        cancel()
        task = nil
        operation = nil
        challenge = nil
        verification = nil
        selectedLicenseId = ""
        acknowledgeTransfer = false
        otp = ""
        error = ""
        requestId = UUID()
    }

    private func cancel() { task?.cancel(); if let operation { licensing.cancelRecovery(operation) } }
    private func close() { cancel(); dismiss() }
}
