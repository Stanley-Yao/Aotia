import SwiftUI
import AppKit

struct Q4DownloadView: View {
    @ObservedObject var runtime: RuntimeSettings
    @AppStorage("interfaceLanguage") private var language = "zh-Hans"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "Hy-MT2 1.8B Q4_K_M · 1.13 GB").font(.headline)
            if runtime.q4Installed {
                Text(AppLocalization.text("已找到本地模型，启用时会校验。", language: language)).foregroundStyle(.secondary)
                if runtime.q4NeedsRepair {
                    Text(AppLocalization.text("校验失败：请将这个模型文件移出模型文件夹，刷新后重新下载。", language: language)).foregroundStyle(.red)
                    HStack {
                        Button(AppLocalization.text("查看模型文件", language: language)) {
                            NSWorkspace.shared.activateFileViewerSelecting([runtime.modelDirectory.appendingPathComponent(Q4ModelDownload.filename)])
                        }
                        Button(AppLocalization.text("刷新列表", language: language)) { runtime.refreshModels() }
                    }.disabled(runtime.isBusy)
                }
            } else {
                Text(AppLocalization.text("首次使用需要下载。完成后可离线翻译，测试时模型运行内存约 2.5 GB，实际用量可能变化。", language: language))
                    .font(.callout).foregroundStyle(.secondary)
                if runtime.isDownloadingQ4 {
                    if runtime.isVerifyingQ4 { ProgressView().controlSize(.small) }
                    else {
                        ProgressView(value: Double(runtime.downloadedBytes), total: Double(Q4ModelDownload.bytes))
                        Text(verbatim: "\(ByteCountFormatter.string(fromByteCount: runtime.downloadedBytes, countStyle: .file)) / 1.13 GB")
                            .font(.caption.monospacedDigit())
                    }
                    Button(AppLocalization.text("取消下载", language: language)) { runtime.cancelQ4Download() }
                } else {
                    Button(AppLocalization.text("下载模型（1.13 GB）", language: language)) { runtime.downloadQ4() }
                        .buttonStyle(.borderedProminent).disabled(runtime.isBusy)
                }
            }
            if !runtime.q4DownloadMessage.isEmpty {
                Text(AppLocalization.render(runtime.q4DownloadMessage, language: language)).font(.callout).textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}
