import SwiftUI
import Combine
import Sparkle

@MainActor
final class AppUpdater: ObservableObject {
    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var automaticallyChecks = false
    @Published private(set) var automaticallyDownloads = false
    @Published private(set) var error = ""
    let isConfigured: Bool
    private var controller: SPUStandardUpdaterController?

    init() {
        isConfigured = UpdateConfiguration(info: Bundle.main.infoDictionary ?? [:]) != nil
        guard isConfigured, !CommandLine.arguments.contains("--benchmark-output") else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates).receive(on: RunLoop.main).assign(to: &$canCheckForUpdates)
        updater.publisher(for: \.automaticallyChecksForUpdates).receive(on: RunLoop.main).assign(to: &$automaticallyChecks)
        updater.publisher(for: \.automaticallyDownloadsUpdates).receive(on: RunLoop.main).assign(to: &$automaticallyDownloads)
        do { try updater.start() }
        catch { self.error = error.localizedDescription }
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        controller?.checkForUpdates(nil)
    }

    func setAutomaticallyChecks(_ enabled: Bool) {
        controller?.updater.automaticallyChecksForUpdates = enabled
    }

    func setAutomaticallyDownloads(_ enabled: Bool) {
        controller?.updater.automaticallyDownloadsUpdates = enabled
    }
}

struct UpdateSettingsView: View {
    @ObservedObject var updater: AppUpdater

    var body: some View {
        if updater.isConfigured {
            Toggle("自动检查更新", isOn: Binding(get: { updater.automaticallyChecks }, set: { updater.setAutomaticallyChecks($0) }))
            Toggle("自动下载并安装更新", isOn: Binding(get: { updater.automaticallyDownloads }, set: { updater.setAutomaticallyDownloads($0) }))
                .disabled(!updater.automaticallyChecks)
            Button("检查更新…", action: updater.checkForUpdates)
                .disabled(!updater.canCheckForUpdates)
            if !updater.error.isEmpty { Text(updater.error).foregroundStyle(.red).textSelection(.enabled) }
        } else {
            Text("应用更新渠道尚未配置；当前使用本机编译版本。")
            Button("检查更新…", action: updater.checkForUpdates).disabled(true)
        }
    }
}

struct UpdateCommands: Commands {
    @ObservedObject var updater: AppUpdater
    @AppStorage("interfaceLanguage") private var interfaceLanguage = "zh-Hans"

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(AppLocalization.text("检查更新…", language: interfaceLanguage), action: updater.checkForUpdates)
                .disabled(!updater.canCheckForUpdates)
        }
    }
}
