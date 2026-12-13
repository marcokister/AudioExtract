import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // kein Dock-Symbol, nur Punkt und Menüleiste
app.run()
