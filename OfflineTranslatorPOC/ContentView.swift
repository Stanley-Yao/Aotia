import SwiftUI
import AppKit
import Translation
import UniformTypeIdentifiers

struct ContentView: View {
    let isCompact: Bool
    private let onSelectionCaptured: (() -> Void)?
    @Environment(\.openSettings) private var openSettings
    @EnvironmentObject private var selectionReader: SelectedTextReader
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var runtime: RuntimeSettings
    @AppStorage("translationSource") private var source = "en"
    @AppStorage("translationTarget") private var target = "zh-Hans"
    @AppStorage("interfaceLanguage") private var interfaceLanguage = "zh-Hans"
    @AppStorage("translationTheme") private var theme = "system"
    @AppStorage("translationFontSize") private var fontSize = 14.0
    @AppStorage("translationAutoTranslate") private var autoTranslate = true
    @AppStorage("rephraseStyle") private var rephraseStyle = RephraseStyle.proofreading.rawValue
    @State private var activeSource = "en"
    @State private var activeTarget = "zh-Hans"
    @AppStorage("translationEngine") private var selectedEngine = "apple"
    @State private var activeEngine = "apple"
    @State private var text = "Hello! Can you help me find the nearest train station?"
    @State private var configuration: TranslationSession.Configuration?
    @State private var isRunning = false
    @State private var languageChangeTask: Task<Void, Never>?
    @State private var loadingPhase = LoadingPhase.reading
    @State private var loadingStartedAt = Date()
    @State private var benchmark = false
    @State private var benchmarkExpanded = false
    @State private var output = ""
    @State private var resultIsRephrase = false
    @State private var resultIsReply = false
    @State private var replyGenerationTask: Task<Void, Never>?
    @State private var replyRequestID = UUID()
    @State private var replyExpanded = false
    @State private var replyIntent = ""
    @AppStorage("replyTone") private var replyTone = ReplyTone.professional.rawValue
    @State private var status = "准备好后可断网验证。首次使用可能需要下载语言资源。"
    @State private var report: BenchmarkReport?
    @State private var exportDocument = ReportDocument()
    @State private var exporting = false
    private var languages: [TranslationLanguage] {
        TranslationLanguages.targets.filter { selectedEngine != "apple" || services.appleLanguageCodes.contains($0.code) }
    }

    init(isCompact: Bool = false, onSelectionCaptured: (() -> Void)? = nil) {
        self.isCompact = isCompact
        self.onSelectionCaptured = onSelectionCaptured
        if isCompact {
            _text = State(initialValue: "")
            _status = State(initialValue: "正在读取原应用的选中文字…")
        }
    }

    static var selectionPanelSize: NSSize {
        let available = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        return NSSize(width: min(940, available.width - 60), height: min(720, available.height - 60))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: isCompact ? 14 : 18) {
            header
            if selectionReader.needsPermission {
                accessibilityGuidance
            }
            if !isCompact || !selectionReader.needsPermission {
                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("翻译引擎", selection: $selectedEngine) {
                            Text("苹果内置翻译").tag("apple")
                            Text(verbatim: HyMTTranslationEngine.modelName("hy-mt2-1.8b-1.25bit")).tag("hymt")
                            Text(verbatim: HyMTTranslationEngine.modelName("hy-mt2-1.8b-q4")).tag("hymt-q4")
                        }.disabled(isRunning || runtime.isBusy)
                        HStack {
                            Picker("原文", selection: $source) {
                                Text("自动识别").tag("auto")
                                ForEach(languages) { Text(AppLocalization.languageName($0.code, interface: interfaceLanguage)).tag($0.code) }
                                if source != "auto", !languages.contains(where: { $0.code == source }) {
                                    Text("当前语言不可用").tag(source)
                                }
                            }
                            Button {
                                let previousSource = source
                                source = target
                                target = previousSource
                            } label: {
                                Image(systemName: "arrow.left.arrow.right")
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.borderless)
                            .disabled(source == "auto")
                            .help("交换语言")
                            .accessibilityLabel(Text("交换语言"))
                            Picker("译为", selection: $target) {
                                ForEach(languages) { Text(AppLocalization.languageName($0.code, interface: interfaceLanguage)).tag($0.code) }
                                if !languages.contains(where: { $0.code == target }) {
                                    Text("当前语言不可用").tag(target)
                                }
                            }
                        }.disabled(isRunning || runtime.isBusy)
                    }
                }
                if selectedEngine == "hymt-q4", !runtime.q4Installed || runtime.isDownloadingQ4 || runtime.q4NeedsRepair {
                    Q4DownloadView(runtime: runtime)
                }
                actionRow
                if replyExpanded { replyControls }
                if isCompact, !selectionReader.captureMethod.isEmpty {
                    Text(AppLocalization.render(selectionReader.captureMethod, language: interfaceLanguage)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if isRunning {
                    loadingStatus
                } else {
                    Text(AppLocalization.render(status, language: interfaceLanguage)).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        .lineLimit(2)
                        .help(AppLocalization.render(status, language: interfaceLanguage))
                }
                HStack(alignment: .top, spacing: 16) {
                    sourceSection
                    resultSection
                }
                .frame(maxHeight: .infinity)
                .layoutPriority(1)
                if isCompact, let sample = report?.samples.first {
                    Text("\(report?.engine ?? "") · " + AppLocalization.format("%.0f 毫秒", language: interfaceLanguage, sample.milliseconds)).font(.caption).foregroundStyle(.secondary)
                }
                #if DEBUG
                if !isCompact {
                    ScrollView { benchmarkSection }
                        .frame(height: benchmarkExpanded ? 180 : 28)
                }
                #endif
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(isCompact ? 20 : 24)
        .tint(.indigo)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image("BrandIcon")
                .resizable()
                .scaledToFit()
                .frame(width: isCompact ? 36 : 44, height: isCompact ? 36 : 44)
                .clipShape(RoundedRectangle(cornerRadius: isCompact ? 9 : 11, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Aotia - AI Offline Translator in App")
                    .font(isCompact ? .headline : .title.bold())
                if isCompact {
                    Text("选区翻译").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !isCompact {
                Button("翻译选区", systemImage: "text.cursor") { services.showSelectionPanel() }
            }
            Button { services.showSettings() } label: {
                Image(systemName: "gearshape").accessibilityLabel("设置")
            }
                .buttonStyle(.borderless)
        }
        .padding(.top, isCompact ? 2 : 0)
    }

    private var sourceSection: some View {
        GroupBox {
            Group {
                if isCompact {
                    ScrollView {
                        Text(text.isEmpty ? AppLocalization.text(isRunning ? "正在获取选中文字…" : "请在原应用选中文字，再点菜单栏翻译图标。", language: interfaceLanguage) : text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .font(.system(size: fontSize))
                            .textSelection(.enabled)
                    }
                } else {
                    TextEditor(text: $text)
                        .font(.system(size: fontSize))
                        .disabled(isRunning || runtime.isBusy)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } label: {
            Text(LocalizedStringKey(isCompact ? "选中的原文" : "输入"))
                .font(.headline)
        }
    }

    private var actionRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if isCompact {
                    Button("重新读取选区") {
                        Task { await captureSelection() }
                    }
                    .disabled(isRunning || runtime.isBusy)
                }
                Button("翻译") { begin(benchmark: false) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isRunning || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if isCompact {
                    Button(resultIsReply ? "复制回复" : resultIsRephrase ? "复制润色结果" : "复制译文") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(output, forType: .string)
                    }
                    .disabled(output.isEmpty || isRunning)
                }
            }
            HStack(spacing: 10) {
                Button("帮我回复（Beta）") { replyExpanded.toggle() }
                    .disabled(isRunning || runtime.isBusy)
                Button("润色（实验性）") { beginRephrase() }
                    .disabled(isRunning || runtime.isBusy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Picker("Rephrase style", selection: $rephraseStyle) {
                    ForEach(RephraseStyle.allCases, id: \.rawValue) { style in
                        Text(verbatim: style.title).tag(style.rawValue)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 190)
                .disabled(isRunning || runtime.isBusy)
            }
            Text("实验性润色：使用 Hy-MT2，请检查原意。")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var replyControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("我的回复意图").font(.headline)
            TextField("输入你真正想表达的意思，例如：我不愿意，请他自己安排。", text: $replyIntent, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...3)
                .disabled(isRunning || runtime.isBusy)
            HStack {
                Picker("帮我回复（Beta）", selection: $replyTone) {
                    ForEach(ReplyTone.allCases, id: \.rawValue) { tone in
                        Text(LocalizedStringKey(tone.title)).tag(tone.rawValue)
                    }
                }.labelsHidden().frame(maxWidth: 190)
                    .disabled(isRunning || runtime.isBusy)
                Button("生成回复") { beginReply() }
                    .buttonStyle(.borderedProminent)
                    .disabled(isRunning || runtime.isBusy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || replyIntent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !runtime.q4Installed)
                Button("复制回复") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(output, forType: .string)
                }.disabled(!resultIsReply || output.isEmpty || isRunning)
            }
            Text("回复使用本地 Hy-MT2 Q4。仅生成草稿，请检查意图后复制；不会自动发送。")
                .font(.caption).foregroundStyle(.secondary)
            if !runtime.q4Installed || runtime.isDownloadingQ4 || runtime.q4NeedsRepair {
                Q4DownloadView(runtime: runtime)
            }
        }
    }

    private var resultSection: some View {
        GroupBox {
            Group {
                if isRunning {
                    VStack(alignment: .leading, spacing: 12) {
                        RoundedRectangle(cornerRadius: 4).fill(.quaternary).frame(height: 10)
                        RoundedRectangle(cornerRadius: 4).fill(.quaternary).frame(height: 10)
                        RoundedRectangle(cornerRadius: 4).fill(.quaternary).frame(width: isCompact ? 220 : 300, height: 10)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 8)
                    .accessibilityLabel("等待译文")
                } else {
                    ScrollView {
                        Text(output.isEmpty ? AppLocalization.text("译文将显示在这里", language: interfaceLanguage) : output)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .font(.system(size: fontSize))
                            .textSelection(.enabled)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } label: {
            Text(resultIsReply ? "回复草稿" : resultIsRephrase ? "润色结果" : "译文").font(.headline)
        }
    }

    private var benchmarkSection: some View {
        DisclosureGroup("运行基准测试", isExpanded: $benchmarkExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button("运行基准测试") { begin(benchmark: true) }
                        .disabled(isRunning || !["en", "zh-Hans"].contains(source))
                    Button("导出 JSON") { exportReport() }
                        .disabled(report == nil || isRunning)
                }
                if let report {
                    Text("\(report.engine) · \(report.sourceLanguage) → \(report.targetLanguage)").font(.headline)
                    Text(AppLocalization.format(selectedEngine == "apple" ? "准备耗时 %.2f ms（可能含下载）" : "服务检查耗时 %.2f ms（模型已驻留）", language: interfaceLanguage, report.preparationMilliseconds))
                    Table(report.samples) {
                        TableColumn("阶段", value: \.phase).width(110)
                        TableColumn("输入") { sample in Text(sample.source).lineLimit(2) }
                        TableColumn("耗时 ms") { sample in Text(String(format: "%.2f", sample.milliseconds)) }.width(90)
                        TableColumn("进程 RSS MiB") { sample in
                            Text(sample.residentBytes.map { String(format: "%.1f", Double($0) / 1_048_576) } ?? AppLocalization.text("不可用", language: interfaceLanguage))
                        }.width(115)
                    }
                    .frame(minHeight: 180)
                }
                Text("session-first 是本会话首条请求，不等于清空系统缓存后的冷启动。RSS 只覆盖本应用，不包含 Apple 翻译服务或 Hy-MT2 推理进程。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 8)
        }
    }

    var body: some View {
        Group {
            if isCompact {
                content
                    .frame(minWidth: 760, minHeight: 560, alignment: .topLeading)
            } else {
                content.frame(minWidth: 900, minHeight: 720)
            }
        }
        .environment(\.locale, AppLocalization.locale(interfaceLanguage))
        .environment(\.layoutDirection, AppLocalization.isRightToLeft(interfaceLanguage) ? .rightToLeft : .leftToRight)
        .onAppear {
            if !isCompact { services.registerSettingsAction(openSettings) }
        }
        .onChange(of: interfaceLanguage) { services.applyInterfaceLanguage(interfaceLanguage) }
        .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
        .focusedSceneValue(\.translationEngineSelection, Binding(
            get: { selectedEngine },
            set: { if !isRunning { selectedEngine = $0 } }
        ))
        .focusedSceneValue(\.translationIsRunning, isRunning || runtime.isBusy)
        .translationTask(configuration) { session in
            guard activeEngine == "apple", isRunning else { return }
            await perform(engine: AppleTranslationEngine(session: session))
        }
        .onChange(of: selectedEngine) {
            if !isRunning { configuration = nil }
            scheduleLanguageTranslation(prepareModelIfEmpty: true)
        }
        .onChange(of: runtime.q4Installed) {
            if selectedEngine == "hymt-q4", runtime.q4Installed { scheduleLanguageTranslation(prepareModelIfEmpty: true) }
        }
        .onChange(of: [source, target]) { scheduleLanguageTranslation() }
        .onChange(of: rephraseStyle) {
            if resultIsRephrase, !isRunning, !runtime.isBusy { beginRephrase() }
        }
        .onChange(of: [replyIntent, replyTone]) {
            if resultIsReply, !isRunning {
                output = ""
                report = nil
                status = "输入已更改，请重新生成回复。"
            }
        }
        .onChange(of: text) {
            if resultIsReply, !isRunning {
                output = ""
                status = "输入已更改，请重新生成回复。"
            }
        }
        .onDisappear {
            languageChangeTask?.cancel()
            if replyGenerationTask != nil {
                replyGenerationTask?.cancel()
                replyGenerationTask = nil
                replyRequestID = UUID()
                isRunning = false
                output = ""
                status = "回复已取消。"
            }
        }
        .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .json, defaultFilename: "translation-benchmark") { result in
            switch result {
            case .success: status = "JSON 已导出。"
            case .failure(let error): status = "导出失败：\(error.localizedDescription)"
            }
        }
        .task {
            runtime.refreshModels()
            if CommandLine.arguments.contains("--hymt") { selectedEngine = HyMTTranslationEngine.currentModelID == "hy-mt2-1.8b-q4" ? "hymt-q4" : "hymt" }
            var granted = selectionReader.refreshPermission()
            if isCompact { await captureSelection() }
            else if CommandLine.arguments.contains("--auto-benchmark") { begin(benchmark: true) }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
                let latest = selectionReader.refreshPermission()
                if isCompact, latest, !granted { await captureSelection() }
                granted = latest
            }
        }
    }

    private enum LoadingPhase {
        case reading, preparing, translating, rephrasing, replying
        var title: String {
            switch self {
            case .reading: "正在读取选区"
            case .preparing: "正在准备翻译引擎"
            case .translating: "正在生成译文"
            case .rephrasing: "正在润色原文"
            case .replying: "正在生成回复"
            }
        }
    }

    private var loadingStatus: some View {
        HStack(alignment: .center, spacing: 12) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedStringKey(loadingPhase.title)).font(.callout.weight(.semibold))
                Text(LocalizedStringKey(loadingPhase == .reading ? "正在从原应用获取文字" :
                     activeEngine != "apple" ? "混元 Hy-MT2 · 本机模型" : "苹果内置翻译 · 首次使用可能需要下载语言资源"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            TimelineView(.periodic(from: loadingStartedAt, by: 1)) { context in
                Text(AppLocalization.format("%ld 秒", language: interfaceLanguage, Int(max(0, context.date.timeIntervalSince(loadingStartedAt)))))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }

    private var accessibilityGuidance: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("开启辅助功能，才能翻译其他应用的选中文字").font(.headline)
                Text("1. 打开系统设置的“辅助功能”页面。\n2. 找到 Aotia，打开右侧开关。\n3. 若列表没有此应用，点击“＋”添加当前应用。")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("打开辅助功能设置") { selectionReader.requestPermission() }
                        .buttonStyle(.borderedProminent)
                    Button("重新检测") { _ = selectionReader.refreshPermission() }
                }
                Text("开启前此提示会一直保留；授权后自动检测。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @MainActor private func captureSelection() async {
        guard !isRunning else { return }
        text = ""
        replyIntent = ""
        output = ""
        report = nil
        resultIsRephrase = false
        resultIsReply = false
        isRunning = true
        loadingPhase = .reading
        loadingStartedAt = Date()
        status = "正在读取选中文字…"
        do {
            let captured = try await selectionReader.capture()
            try Task.checkCancellation()
            text = captured
            onSelectionCaptured?()
            isRunning = false
            if autoTranslate { begin(benchmark: false) }
            else { status = "选区已读取，点击翻译开始。" }
        } catch {
            isRunning = false
            status = error is CancellationError ? "读取已取消。" : error.localizedDescription
            if !(error is CancellationError), error as? SelectionError != .sourceChanged { onSelectionCaptured?() }
        }
    }

    @MainActor private func scheduleLanguageTranslation(prepareModelIfEmpty: Bool = false) {
        languageChangeTask?.cancel()
        report = nil
        output = ""
        status = "目标语言已切换。"
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (prepareModelIfEmpty && selectedEngine != "apple") else { return }
        runtime.refreshModels()
        guard selectedEngine != "hymt-q4" || runtime.q4Installed else {
            status = "请先下载 Hy-MT2 Q4 模型，再开始翻译。"
            return
        }
        let requestedEngine = selectedEngine
        let requestedSource = source
        let requestedTarget = target
        languageChangeTask = Task { @MainActor in
            do {
                // Coalesce language swaps and rapid picker changes into one request.
                try await Task.sleep(for: .milliseconds(150))
                while isRunning || runtime.isBusy { try await Task.sleep(for: .milliseconds(50)) }
                try Task.checkCancellation()
                guard source == requestedSource, target == requestedTarget, selectedEngine == requestedEngine else { return }
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    isRunning = true
                    defer { isRunning = false }
                    try await services.runtime.useModel(HyMTTranslationEngine.modelID(for: requestedEngine))
                    return
                }
                if resultIsReply, replyExpanded { beginReply() }
                else { begin(benchmark: false) }
            } catch {
                if !(error is CancellationError) { status = "运行失败：\(error.localizedDescription)" }
            }
        }
    }

    private func begin(benchmark: Bool) {
        guard !isRunning else { return }
        guard checkLicenseAccess() else { return }
        resultIsRephrase = false
        resultIsReply = false
        runtime.refreshModels()
        guard selectedEngine != "hymt-q4" || runtime.q4Installed else {
            status = "请先下载 Hy-MT2 Q4 模型，再开始翻译。"
            return
        }
        languageChangeTask?.cancel()
        languageChangeTask = nil
        guard source == "auto" || source != target else {
            report = nil
            output = ""
            status = "原文语言和目标语言相同，请选择不同的目标语言。"
            return
        }
        activeSource = source
        activeTarget = target
        activeEngine = selectedEngine
        loadingPhase = .preparing
        loadingStartedAt = Date()
        self.benchmark = benchmark
        report = nil
        output = ""
        isRunning = true
        status = selectedEngine != "apple" ? "正在检查本机模型并翻译…" : "正在准备语言资源并运行…"
        if selectedEngine != "apple" {
            Task {
                do {
                    let modelID = HyMTTranslationEngine.modelID(for: activeEngine)
                    try await runtime.withModel(modelID) {
                        await perform(engine: HyMTTranslationEngine(targetLanguage: activeTarget, modelID: modelID))
                    }
                } catch {
                    isRunning = false
                    status = "运行失败：\(error.localizedDescription)"
                }
            }
            return
        }
        Task { await configureApple() }
    }

    private func beginReply() {
        guard !isRunning, !runtime.isBusy else { return }
        guard checkLicenseAccess() else { return }
        runtime.refreshModels()
        guard runtime.q4Installed else {
            status = "请先下载 Hy-MT2 Q4 模型，再生成回复。"
            return
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !replyIntent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            status = "请输入收到的消息和你的回复意图。"
            return
        }
        languageChangeTask?.cancel()
        languageChangeTask = nil
        configuration = nil
        activeEngine = "hymt-q4"
        resultIsReply = true
        resultIsRephrase = false
        report = nil
        output = ""
        isRunning = true
        loadingPhase = .preparing
        loadingStartedAt = Date()
        let message = text, intent = replyIntent, destination = target
        let tone = ReplyTone(rawValue: replyTone) ?? .professional
        let requestID = UUID()
        replyRequestID = requestID
        replyGenerationTask?.cancel()
        replyGenerationTask = Task { @MainActor in
            defer {
                if replyRequestID == requestID {
                    isRunning = false
                    replyGenerationTask = nil
                }
            }
            do {
                try await runtime.withModel("hy-mt2-1.8b-q4") {
                    let engine = HyMTTranslationEngine(targetLanguage: destination, modelID: "hy-mt2-1.8b-q4")
                    try await engine.prepare()
                    guard checkLicenseAccess() else { return }
                    loadingPhase = .replying
                    let draft = try await engine.reply(to: message, intent: intent, tone: tone)
                    try Task.checkCancellation()
                    guard replyRequestID == requestID else { return }
                    output = draft
                    status = "回复生成完成，请检查是否保留你的意图。"
                }
            } catch {
                guard !Task.isCancelled, replyRequestID == requestID else { return }
                output = ""
                status = "运行失败：\(error.localizedDescription)"
            }
        }
    }

    private func beginRephrase() {
        guard !isRunning, !runtime.isBusy else { return }
        guard checkLicenseAccess() else { return }
        runtime.refreshModels()
        guard selectedEngine != "hymt-q4" || runtime.q4Installed else {
            status = "请先下载 Hy-MT2 Q4 模型，再开始翻译。"
            return
        }
        languageChangeTask?.cancel()
        languageChangeTask = nil
        configuration = nil
        activeEngine = selectedEngine == "hymt-q4" ? "hymt-q4" : "hymt"
        resultIsRephrase = true
        resultIsReply = false
        report = nil
        output = ""
        isRunning = true
        loadingPhase = .preparing
        loadingStartedAt = Date()
        let original = text
        let style = RephraseStyle(rawValue: rephraseStyle) ?? .proofreading
        let modelID = HyMTTranslationEngine.modelID(for: activeEngine)
        Task { @MainActor in
            defer { isRunning = false }
            do {
                try await runtime.withModel(modelID) {
                    let engine = HyMTTranslationEngine(modelID: modelID)
                    try await engine.prepare()
                    guard checkLicenseAccess() else { return }
                    loadingPhase = .rephrasing
                    output = try await engine.rephrase(original, style: style)
                    status = "实验性润色：使用 Hy-MT2，请检查原意。"
                }
            } catch {
                output = ""
                status = "运行失败：\(error.localizedDescription)"
            }
        }
    }

    @MainActor private func configureApple() async {
        guard checkLicenseAccess() else { isRunning = false; return }
        do {
            let availability = LanguageAvailability()
            let destination = Locale.Language(identifier: activeTarget)
            let origin = activeSource == "auto" ? nil : Locale.Language(identifier: activeSource)
            let support: LanguageAvailability.Status
            if let origin {
                support = await availability.status(from: origin, to: destination)
            } else {
                support = try await availability.status(for: text, to: destination)
            }
            guard support != .unsupported else {
                throw NSError(domain: "TranslationLanguage", code: 1, userInfo: [NSLocalizedDescriptionKey: "苹果翻译不支持此语言组合，或原文与目标语言相同。请调整语言设置。"])
            }
            guard checkLicenseAccess() else { isRunning = false; return }
            if var existing = configuration, existing.source == origin, existing.target == destination {
                existing.invalidate()
                configuration = existing
            } else {
                configuration = .init(source: origin, target: destination)
            }
        } catch {
            isRunning = false
            status = "运行失败：\(error.localizedDescription)"
        }
    }

    @MainActor private func perform(engine: any TranslationEngine) async {
        defer { isRunning = false }
        guard checkLicenseAccess() else { return }
        do {
            let texts = benchmark ? benchmarkTexts : [text]
            let result = try await BenchmarkRunner().run(engine: engine, source: activeSource, target: activeTarget, texts: texts, repetitions: benchmark ? 3 : 0, onPrepared: { loadingPhase = .translating })
            guard selectedEngine == activeEngine, source == activeSource, target == activeTarget else {
                report = nil
                output = ""
                status = "翻译设置已更改，请按当前设置重新翻译。"
                return
            }
            report = result
            output = result.samples.first?.translation ?? ""
            status = isCompact ? "翻译完成。" : "完成 \(result.samples.count) 条测量。导出 JSON 可查看每条原文和译文。"
        } catch {
            report = nil
            status = "运行失败：\(error.localizedDescription)"
        }
    }

    private func checkLicenseAccess() -> Bool {
        guard services.licensing.refreshAccess() else {
            status = services.licensing.blockedMessage(chinese: AppLocalization.resolvedCode(interfaceLanguage).hasPrefix("zh"))
            return false
        }
        return true
    }

    private var benchmarkTexts: [String] { BenchmarkRunner.texts(for: activeSource) }

    private func exportReport() {
        guard let report else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            exportDocument = ReportDocument(data: try encoder.encode(report))
            exporting = true
        } catch { status = "编码失败：\(error.localizedDescription)" }
    }


}

struct ReportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data = Data()
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private extension View {
    @ViewBuilder func labelsHiddenIfCompact(_ compact: Bool) -> some View {
        if compact { self.labelsHidden() } else { self }
    }
}
