import SwiftUI

struct CrashReportSettingsSection: View {
    @ObservedObject var reporter: CrashReporter
    let language: String
    private var chinese: Bool { AppLocalization.resolvedCode(language).hasPrefix("zh") }

    var body: some View {
        Section(chinese ? "诊断" : "Diagnostics") {
            Toggle(chinese ? "匿名崩溃报告（可选）" : "Anonymous crash reports (optional)",
                   isOn: Binding(get: { reporter.isEnabled }, set: { reporter.setEnabled($0) }))
            Text(chinese
                 ? "默认关闭。开启后，仅发送崩溃类型、App 与 macOS 版本、芯片架构及应用代码堆栈位置。不包含原文、译文、选区、剪贴板、邮箱、激活码、设备标识、用户名或文件路径。待发送报告超过 7 天后，会在应用下次处理报告时丢弃；关闭后取消发送并删除待发送报告，已送达的报告无法撤回。网络服务会处理 IP 地址，但不会将其存入报告或访问日志。"
                 : "Off by default. Sends only crash type, app and macOS versions, chip architecture, and app code stack positions. Excludes source text, translations, selections, clipboard, email, activation codes, device IDs, usernames, and file paths. Pending reports older than 7 days are discarded the next time the app processes reports. Turning this off cancels uploads and deletes pending reports; reports already delivered cannot be recalled. The network service processes your IP address but does not store it in reports or access logs.")
                .font(.caption).foregroundStyle(.secondary)
            if reporter.cleanupFailed {
                Text(chinese ? "报告发送已关闭，但无法删除本地待发送报告。请检查本机文件权限后重启应用重试。" : "Reporting is off, but pending local reports could not be deleted. Check local file permissions and restart the app to retry cleanup.")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }
}
