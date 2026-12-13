import AppKit
import ServiceManagement

/// Autostart beim Anmelden des Benutzers (Anmeldeobjekte), über SMAppService.
final class LoginItem: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var needsApproval = false

    init() { refresh() }

    func refresh() {
        let status = SMAppService.mainApp.status
        enabled = status == .enabled
        needsApproval = status == .requiresApproval
    }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Autostart konnte nicht geändert werden"
            alert.informativeText = "Lege AudioExtract in den Ordner „Programme“ und versuche es erneut.\n\n\(error.localizedDescription)"
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        refresh()
        if needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func toggle() { set(!enabled) }
}
