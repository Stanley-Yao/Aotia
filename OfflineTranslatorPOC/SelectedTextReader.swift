import AppKit
@preconcurrency import ApplicationServices
import Combine
import CoreGraphics

@MainActor
final class SelectedTextReader: ObservableObject {
    @Published private(set) var needsPermission = false
    @Published private(set) var captureMethod = ""
    private var sourceApplication: NSRunningApplication?
    private var activationObserver: AnyCancellable?
    private let permissionCheck: () -> Bool
    private var isOpeningPermissionSettings = false

    init(permissionCheck: @escaping () -> Bool = AXIsProcessTrusted) {
        self.permissionCheck = permissionCheck
        needsPermission = !permissionCheck()
        if let application = NSWorkspace.shared.frontmostApplication {
            remember(application.processIdentifier)
        }
        activationObserver = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] notification in
                guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = application.processIdentifier
                Task { @MainActor in self?.remember(pid) }
            }
    }

    func refreshPermission() -> Bool {
        let granted = permissionCheck()
        if needsPermission == granted { needsPermission = !granted }
        return granted
    }

    func requestPermission() {
        isOpeningPermissionSettings = true
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if !refreshPermission(), let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func capture() async throws -> String {
        try Task.checkCancellation()
        captureMethod = ""
        _ = refreshPermission()
        guard !needsPermission else { throw SelectionError.permissionRequired }
        if let application = NSWorkspace.shared.frontmostApplication {
            remember(application.processIdentifier)
        }
        guard let application = sourceApplication, !application.isTerminated else { throw SelectionError.noSource }
        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 1)
        if let focused = attribute(appElement, kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() {
            let element = focused as! AXUIElement
            if attribute(element, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole {
                throw SelectionError.protectedField
            }
            if let selection = attribute(element, kAXSelectedTextAttribute) as? String,
               !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try Task.checkCancellation()
                captureMethod = "\(application.localizedName ?? "原应用") · 系统选区"
                return selection
            }
        }
        return try await copySelection(from: application)
    }

    private func remember(_ pid: pid_t) {
        guard pid != ProcessInfo.processInfo.processIdentifier,
              let application = NSRunningApplication(processIdentifier: pid),
              application.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        if isOpeningPermissionSettings, application.bundleIdentifier == "com.apple.systempreferences" { return }
        isOpeningPermissionSettings = false
        sourceApplication = application
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    static func copiedText(initialCount: Int, observedCount: Int, finalCount: Int, text: String?) throws -> String {
        guard observedCount != initialCount else { throw SelectionError.noSelection }
        guard finalCount == observedCount else { throw SelectionError.sourceChanged }
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw SelectionError.noSelection }
        return text
    }

    private func copySelection(from application: NSRunningApplication) async throws -> String {
        // Chromium ignores synthetic Copy when another app/panel owns keyboard focus.
        // Restore the source before taking the clipboard snapshot or sending any keys.
        try Task.checkCancellation()
        let foregroundPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard foregroundPID == application.processIdentifier || foregroundPID == ProcessInfo.processInfo.processIdentifier else { throw SelectionError.sourceChanged }
        guard sourceApplication?.processIdentifier == application.processIdentifier,
              !application.isTerminated, application.activate(options: []) else { throw SelectionError.sourceChanged }
        let activationDeadline = ContinuousClock.now.advanced(by: .seconds(1))
        while NSWorkspace.shared.frontmostApplication?.processIdentifier != application.processIdentifier {
            try Task.checkCancellation()
            guard sourceApplication?.processIdentifier == application.processIdentifier,
                  !application.isTerminated, ContinuousClock.now < activationDeadline else { throw SelectionError.sourceChanged }
            try await Task.sleep(for: .milliseconds(25))
        }
        let pasteboard = NSPasteboard.general
        let initialCount = pasteboard.changeCount
        guard let eventSource = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: eventSource, virtualKey: 8, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: 8, keyDown: false) else { throw SelectionError.noSelection }
        down.flags = .maskCommand
        up.flags = .maskCommand
        try Task.checkCancellation()
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier else { throw SelectionError.sourceChanged }
        down.postToPid(application.processIdentifier)
        up.postToPid(application.processIdentifier)
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            guard sourceApplication?.processIdentifier == application.processIdentifier,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier,
                  !application.isTerminated else { throw SelectionError.sourceChanged }
            if pasteboard.changeCount != initialCount {
                let copiedCount = pasteboard.changeCount
                let selection = pasteboard.string(forType: .string)
                let captured = try Self.copiedText(initialCount: initialCount, observedCount: copiedCount, finalCount: pasteboard.changeCount, text: selection)
                captureMethod = "\(application.localizedName ?? "原应用") · 自动复制选区（已更新剪贴板）"
                return captured
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw SelectionError.noSelection
    }
}

enum SelectionError: LocalizedError, Equatable {
    case permissionRequired, noSource, noSelection, protectedField, sourceChanged
    var errorDescription: String? {
        switch self {
        case .permissionRequired: "需要辅助功能权限。请点“打开辅助功能设置”，在系统设置中启用 Aotia，然后回原应用重新选中文字。"
        case .noSource: "没有可读取的来源应用。请回到原应用选中文字，再点菜单栏翻译图标。"
        case .noSelection: "没有读取到选中文字。该应用可能不提供选区或不响应自动复制，请重新选中文字后再试。"
        case .protectedField: "密码输入框中的内容不读取。"
        case .sourceChanged: "读取期间来源应用或剪贴板发生变化，已停止读取。请回到原应用重新选中文字。"
        }
    }
}
