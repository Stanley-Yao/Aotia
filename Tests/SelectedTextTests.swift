import Foundation

@main
struct SelectedTextTests {
    @MainActor static func main() async throws {
        let result = try SelectedTextReader.copiedText(initialCount: 7, observedCount: 8, finalCount: 8, text: " selected\ntext ")
        precondition(result == " selected\ntext ", "Selection capture must preserve source content, not normalize it")
        for (initial, observed, final, text, expected) in [
            (7, 7, 7, "old clipboard", SelectionError.noSelection),
            (7, 8, 9, "another writer", SelectionError.sourceChanged),
            (7, 8, 8, "   \n", SelectionError.noSelection)
        ] {
            do {
                _ = try SelectedTextReader.copiedText(initialCount: initial, observedCount: observed, finalCount: final, text: text)
                fatalError("Old, concurrently replaced, or empty clipboard data must not become selected text")
            } catch { precondition(error as? SelectionError == expected) }
        }
        do {
            _ = try SelectedTextReader.copiedText(initialCount: 7, observedCount: 8, finalCount: 8, text: nil)
            fatalError("A new non-text copy must not be treated as a selected paragraph")
        } catch { precondition(error as? SelectionError == .noSelection) }
        var permissionGranted = false
        let permissionReader = SelectedTextReader(permissionCheck: { permissionGranted })
        precondition(permissionReader.needsPermission, "Missing permission must show persistent guidance immediately")
        precondition(!permissionReader.refreshPermission() && permissionReader.needsPermission, "Repeated denied checks must keep guidance visible")
        permissionGranted = true
        precondition(permissionReader.refreshPermission() && !permissionReader.needsPermission, "System approval must remove the permission gate without restarting")
        permissionGranted = false
        precondition(!permissionReader.refreshPermission() && permissionReader.needsPermission, "Revoking permission must restore guidance")
        let reader = SelectedTextReader()
        let cancelled = Task { @MainActor in try await reader.capture() }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            fatalError("A cancelled capture must stop before permissions or copy side effects")
        } catch { precondition(error is CancellationError) }
        print("PASS: old clipboard rejection, concurrent replacement rejection, empty/non-text rejection, verbatim content, cancellation before side effects, permission denial/grant/revocation")
    }
}
