import SwiftUI
import AppKit
import Carbon
@preconcurrency import Translation

@MainActor
final class AppServices: ObservableObject {
    let selectionReader = SelectedTextReader()
    let updater = AppUpdater()
    let licensing = LicenseManager()
    let runtime = RuntimeSettings()
    let crashReporter = CrashReporter()
    @Published var shortcutError = ""
    @Published var appleLanguageCodes: Set<String> = []
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var panel: NSPanel?
    private var settingsAction: OpenSettingsAction?

    init() {
        crashReporter.useMetricKit()
        applyInterfaceLanguage(UserDefaults.standard.string(forKey: "interfaceLanguage") ?? "zh-Hans")
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let services = Unmanaged<AppServices>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in services.showSelectionPanel() }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if result == noErr { configureShortcut(UserDefaults.standard.string(forKey: "translationShortcut") ?? "none") }
        else { shortcutError = "无法监听快捷键（\(result)）。" }
        Task { await refreshAppleLanguages() }
    }

    func registerSettingsAction(_ action: OpenSettingsAction) {
        settingsAction = action
    }

    func showSettings() {
        NSApp.activate(ignoringOtherApps: true)
        settingsAction?()
    }

    func configureShortcut(_ choice: String) {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        shortcutError = ""
        guard choice != "none" else { return }
        guard handler != nil else { shortcutError = "快捷键监听不可用。"; return }
        let code = choice == "space" ? kVK_Space : kVK_ANSI_T
        let result = RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4F545043, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        if result != noErr { shortcutError = "快捷键可能被其他应用占用（\(result)），请换一个。" }
    }

    func showSelectionPanel() {
        // A new view starts a fresh capture each time the shortcut is pressed.
        let size = ContentView.selectionPanelSize
        let isNewPanel = panel == nil
        let panel = panel ?? NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = AppLocalization.text("选区翻译")
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = false
        panel.hidesOnDeactivate = false
        panel.contentMinSize = NSSize(width: 760, height: 560)
        panel.isFloatingPanel = UserDefaults.standard.bool(forKey: "selectionWindowAlwaysOnTop")
        panel.level = panel.isFloatingPanel ? .floating : .normal
        panel.contentView = NSHostingView(rootView: ContentView(isCompact: true, onSelectionCaptured: { [weak panel] in
            guard let panel, panel.isVisible, !panel.isMiniaturized else { return }
            panel.orderFrontRegardless()
        }).environmentObject(selectionReader).environmentObject(self).environmentObject(runtime))
        if isNewPanel {
            panel.setFrameAutosaveName("AotiaSelectionTranslation")
            if !panel.setFrameUsingName("AotiaSelectionTranslation") { panel.center() }
        }
        self.panel = panel
        // Keep the source window key while its selected text is being captured.
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        panel.orderFrontRegardless()
    }

    func setSelectionWindowAlwaysOnTop(_ enabled: Bool) {
        panel?.isFloatingPanel = enabled
        panel?.level = enabled ? .floating : .normal
    }

    func applyInterfaceLanguage(_ choice: String) {
        // Standard AppKit menus use the app's language preference on next launch.
        if choice == "system" { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        else { UserDefaults.standard.set([AppLocalization.resolvedCode(choice)], forKey: "AppleLanguages") }
        panel?.title = AppLocalization.text("选区翻译", language: choice)
    }

    func refreshAppleLanguages() async {
        let languages = await LanguageAvailability().supportedLanguages
        appleLanguageCodes = Set(TranslationLanguages.targets.filter { choice in
            let desired = Locale.Language(identifier: choice.code)
            return languages.contains { $0.languageCode == desired.languageCode && ($0.script == nil || desired.script == nil || $0.script == desired.script) }
        }.map(\.code))
    }
}
