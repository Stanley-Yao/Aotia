import SwiftUI
import AppKit
import ServiceManagement
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var selectionReader: SelectedTextReader
    @ObservedObject private var runtime: RuntimeSettings
    init(runtime: RuntimeSettings) { self.runtime = runtime }
    @AppStorage("translationEngine") private var engine = "apple"
    @AppStorage("translationSource") private var source = "en"
    @AppStorage("translationTarget") private var target = "zh-Hans"
    @AppStorage("interfaceLanguage") private var interfaceLanguage = "zh-Hans"
    @AppStorage("translationTheme") private var theme = "system"
    @AppStorage("translationFontSize") private var fontSize = 14.0
    @AppStorage("translationAutoTranslate") private var autoTranslate = true
    @AppStorage("selectionWindowAlwaysOnTop") private var selectionWindowAlwaysOnTop = false
    @AppStorage("translationShortcut") private var shortcut = "none"
    @State private var modelDropTargeted = false
    @State private var loginEnabled = false
    @State private var loginMessage = ""
    private var languages: [TranslationLanguage] {
        TranslationLanguages.targets.filter { engine != "apple" || services.appleLanguageCodes.contains($0.code) }
    }

    var body: some View {
        Form {
            LicenseSettingsView(licensing: services.licensing)
            Section("界面语言") {
                Picker("界面语言", selection: $interfaceLanguage) {
                    Text("跟随系统").tag("system")
                    ForEach(AppLocalization.codes, id: \.self) { code in
                        Text(AppLocalization.nativeName(code)).tag(code)
                    }
                }
            }
            Section("翻译") {
                Picker("默认引擎", selection: $engine) {
                    Text("苹果内置翻译").tag("apple")
                    Text(verbatim: HyMTTranslationEngine.modelName("hy-mt2-1.8b-1.25bit")).tag("hymt")
                    Text(verbatim: HyMTTranslationEngine.modelName("hy-mt2-1.8b-q4")).tag("hymt-q4")
                }.disabled(runtime.isBusy)
                Picker("原文语言", selection: $source) {
                    Text("自动识别").tag("auto")
                    ForEach(languages) { Text(AppLocalization.languageName($0.code, interface: interfaceLanguage)).tag($0.code) }
                    if source != "auto", !languages.contains(where: { $0.code == source }) { Text("当前语言不可用").tag(source) }
                }
                Picker("目标语言", selection: $target) {
                    ForEach(languages) { Text(AppLocalization.languageName($0.code, interface: interfaceLanguage)).tag($0.code) }
                    if !languages.contains(where: { $0.code == target }) { Text("当前语言不可用").tag(target) }
                }
                Text("苹果的语言选项来自本机系统；首次使用可能需要下载语言资源。混元的语言质量需按实际文本检查。")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("读取选区后自动翻译", isOn: $autoTranslate)
            }
            Section("外观") {
                Toggle("翻译窗口保持置顶", isOn: $selectionWindowAlwaysOnTop)
                    .onChange(of: selectionWindowAlwaysOnTop) { services.setSelectionWindowAlwaysOnTop(selectionWindowAlwaysOnTop) }
                Picker("主题", selection: $theme) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                HStack {
                    Slider(value: $fontSize, in: 12...22, step: 1) { Text("原文与译文字号") }
                    Text("\(Int(fontSize)) pt").monospacedDigit().frame(width: 50)
                }
            }
            Section("操作与启动") {
                Picker("选区翻译快捷键", selection: $shortcut) {
                    Text("关闭").tag("none")
                    Text("⌃⌥T").tag("t")
                    Text("⌃⌥Space").tag("space")
                }
                .onChange(of: shortcut) { services.configureShortcut(shortcut) }
                Text("在原应用选中文字后按快捷键，即可打开翻译窗口。")
                    .font(.caption).foregroundStyle(.secondary)
                if !services.shortcutError.isEmpty { Text(AppLocalization.render(services.shortcutError, language: interfaceLanguage)).foregroundStyle(.red) }
                Toggle("登录时启动应用", isOn: Binding(get: { loginEnabled }, set: { loginEnabled = $0; updateLoginItem() }))
                if !loginMessage.isEmpty { Text(AppLocalization.render(loginMessage, language: interfaceLanguage)).font(.caption).foregroundStyle(.secondary) }
            }
            Section("混元模型") {
                Q4DownloadView(runtime: runtime)
                LabeledContent("状态", value: AppLocalization.render(runtime.status, language: interfaceLanguage))
                HStack {
                    Button("检测") { Task { await runtime.run("status") } }
                    Button("启动") { Task { await runtime.run("start") } }
                    Button("停止") { Task { await runtime.run("stop") } }
                    if runtime.isBusy { ProgressView().controlSize(.small) }
                }.disabled(runtime.isBusy)
                LabeledContent("本地模型", value: runtime.modelDirectory.path)
                    .font(.caption).textSelection(.enabled)
                Button("在 Finder 中显示模型") { NSWorkspace.shared.open(runtime.modelDirectory) }
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(runtime.models) { model in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: model.id).font(.caption).textSelection(.enabled)
                                HStack {
                                    Text(LocalizedStringKey(model.role))
                                    Spacer()
                                    Text(verbatim: ByteCountFormatter.string(fromByteCount: model.bytes, countStyle: .file))
                                }.font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        HStack {
                            Button("导入模型…") { chooseModels() }
                            Button("刷新列表") { runtime.refreshModels() }
                        }.disabled(runtime.isBusy)
                        Text("将 GGUF 模型拖到这里")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(modelDropTargeted ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            .dropDestination(for: URL.self) { urls, _ in
                                guard !runtime.isBusy, !urls.isEmpty else { return false }
                                Task { await runtime.importModels(urls) }
                                return true
                            } isTargeted: { modelDropTargeted = $0 }
                    }
                } label: { Text("本地模型") }
                Text(AppLocalization.format("模型文件约 %@；运行内存另计。登录启动应用不会自动启动模型服务。", language: interfaceLanguage, HyMTTranslationEngine.currentModelID == "hy-mt2-1.8b-q4" ? "1.13 GB Q4_K_M" : "440 MiB"))
                    .font(.caption).foregroundStyle(.secondary)
                if !runtime.error.isEmpty { Text(AppLocalization.render(runtime.error, language: interfaceLanguage)).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            }
            Section("权限") {
                LabeledContent("辅助功能", value: AppLocalization.text(selectionReader.needsPermission ? "尚未授权" : "已授权", language: interfaceLanguage))
                Button("打开辅助功能设置") { selectionReader.requestPermission() }
                Button("重新检测权限") { _ = selectionReader.refreshPermission() }
            }
            CrashReportSettingsSection(reporter: services.crashReporter, language: interfaceLanguage)
            Section(AppLocalization.resolvedCode(interfaceLanguage).hasPrefix("zh") ? "帮助与隐私" : "Help and privacy") {
                Link(AppLocalization.resolvedCode(interfaceLanguage).hasPrefix("zh") ? "使用帮助" : "Help", destination: SupportLinks.help(language: interfaceLanguage))
                Link(AppLocalization.resolvedCode(interfaceLanguage).hasPrefix("zh") ? "隐私政策" : "Privacy policy", destination: SupportLinks.privacy(language: interfaceLanguage))
                Link("info@nvapp.ai", destination: URL(string: "mailto:info@nvapp.ai")!)
            }
            Section("版本与更新") {
                LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "POC")
                UpdateSettingsView(updater: services.updater)
                Text(AppLocalization.format("模型更新需验证新权重和推理运行时的兼容性，当前固定使用已验证的 %@ 版本。", language: interfaceLanguage, HyMTTranslationEngine.currentModelID == "hy-mt2-1.8b-q4" ? "1.13 GB Q4_K_M" : "440 MiB"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 700)
        .environment(\.locale, AppLocalization.locale(interfaceLanguage))
        .environment(\.layoutDirection, AppLocalization.isRightToLeft(interfaceLanguage) ? .rightToLeft : .leftToRight)
        .onChange(of: interfaceLanguage) { services.applyInterfaceLanguage(interfaceLanguage) }
        .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
        .task {
            runtime.refreshModels()
            loginEnabled = SMAppService.mainApp.status == .enabled
            if SMAppService.mainApp.status == .requiresApproval { loginMessage = "等待系统批准，请在登录项中允许此应用。" }
            _ = selectionReader.refreshPermission()
            await runtime.run("status")
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                _ = selectionReader.refreshPermission()
            }
        }
    }

    private func chooseModels() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "gguf") ?? .data]
        panel.begin { response in
            guard response == .OK else { return }
            Task { await runtime.importModels(panel.urls) }
        }
    }

    private func updateLoginItem() {
        do {
            if loginEnabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval {
                loginEnabled = false
                loginMessage = "等待系统批准，请在登录项中允许此应用。"
                SMAppService.openSystemSettingsLoginItems()
            } else { loginMessage = "" }
        } catch {
            loginMessage = "无法更改登录启动：\(error.localizedDescription)"
            loginEnabled = SMAppService.mainApp.status == .enabled
        }
    }
}
