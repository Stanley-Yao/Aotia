import SwiftUI
import Translation

@main
@MainActor
struct OfflineTranslatorPOCApp: App {
    @AppStorage("interfaceLanguage") private var interfaceLanguage = "zh-Hans"
    @StateObject private var services = AppServices()
    init() {
        if let index = CommandLine.arguments.firstIndex(of: "--benchmark-output"), CommandLine.arguments.indices.contains(index + 1) {
            let path = CommandLine.arguments[index + 1]
            let useHyMT = CommandLine.arguments.contains("--hymt")
            Task { @MainActor in await BenchmarkCommand.run(path: path, useHyMT: useHyMT) }
        }
    }

    var body: some Scene {
        WindowGroup("Aotia - AI Offline Translator in App") { ContentView().environmentObject(services.selectionReader).environmentObject(services).environmentObject(services.runtime) }
            .commands { TranslationEngineCommands(); SelectionCommands(services: services); UpdateCommands(updater: services.updater) }
        MenuBarExtra(AppLocalization.text("翻译", language: interfaceLanguage), systemImage: "character.bubble") {
            ContentView(isCompact: true).environmentObject(services.selectionReader).environmentObject(services).environmentObject(services.runtime)
                .frame(width: ContentView.selectionPanelSize.width, height: ContentView.selectionPanelSize.height)
        }
        .menuBarExtraStyle(.window)
        Settings { SettingsView(runtime: services.runtime).environmentObject(services.selectionReader).environmentObject(services) }
    }
}

@MainActor
private enum BenchmarkCommand {
    static func run(path: String, useHyMT: Bool) async {
        do {
            var results: [BenchmarkReport] = []
            for source in ["en", "zh-Hans"] {
                let target = source == "en" ? "zh-Hans" : "en"
                let engine: any TranslationEngine
                if useHyMT {
                    engine = HyMTTranslationEngine(targetLanguage: target, modelID: HyMTTranslationEngine.currentModelID)
                } else {
                    let session = TranslationSession(installedSource: Locale.Language(identifier: source), target: Locale.Language(identifier: target))
                    engine = AppleTranslationEngine(session: session)
                }
                results.append(try await BenchmarkRunner().run(engine: engine, source: source, target: target, texts: BenchmarkRunner.texts(for: source), repetitions: 3))
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(results).write(to: URL(fileURLWithPath: path), options: .atomic)
            print("BENCHMARK_OK \(path)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("BENCHMARK_FAILED \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}

private struct TranslationEngineSelectionKey: FocusedValueKey {
    typealias Value = Binding<String>
}

private struct TranslationRunningKey: FocusedValueKey {
    typealias Value = Bool
}

extension FocusedValues {
    var translationIsRunning: Bool? {
        get { self[TranslationRunningKey.self] }
        set { self[TranslationRunningKey.self] = newValue }
    }

    var translationEngineSelection: Binding<String>? {
        get { self[TranslationEngineSelectionKey.self] }
        set { self[TranslationEngineSelectionKey.self] = newValue }
    }
}

private struct TranslationEngineCommands: Commands {
    @AppStorage("interfaceLanguage") private var interfaceLanguage = "zh-Hans"
    @FocusedBinding(\.translationEngineSelection) private var selectedEngine: String?
    @FocusedValue(\.translationIsRunning) private var isRunning: Bool?

    var body: some Commands {
        CommandMenu(AppLocalization.text("翻译引擎", language: interfaceLanguage)) {
            Toggle(AppLocalization.text("苹果内置翻译", language: interfaceLanguage), isOn: Binding(
                get: { selectedEngine == "apple" },
                set: { if $0, isRunning == false { selectedEngine = "apple" } }
            ))
            .disabled(selectedEngine == nil || isRunning != false)
            ForEach(["hymt", "hymt-q4"], id: \.self) { choice in
                Toggle(HyMTTranslationEngine.modelName(HyMTTranslationEngine.modelID(for: choice)), isOn: Binding(
                    get: { selectedEngine == choice },
                    set: { if $0, isRunning == false { selectedEngine = choice } }
                ))
                .disabled(selectedEngine == nil || isRunning != false)
            }
        }
    }
}

private struct SelectionCommands: Commands {
    @AppStorage("interfaceLanguage") private var interfaceLanguage = "zh-Hans"
    @ObservedObject var services: AppServices
    @AppStorage("translationShortcut") private var shortcut = "none"
    var body: some Commands {
        CommandMenu(AppLocalization.text("翻译", language: interfaceLanguage)) {
            Button(AppLocalization.text("翻译选中文字", language: interfaceLanguage)) { services.showSelectionPanel() }
                .keyboardShortcut(shortcut == "none" ? nil : KeyboardShortcut(KeyEquivalent(shortcut == "space" ? " " : "t"), modifiers: [.control, .option]))
        }
    }
}
