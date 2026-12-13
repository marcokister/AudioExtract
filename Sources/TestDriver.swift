import AppKit

/// Nur für automatisierte Tests: Ist die Umgebungsvariable AUDIOEXTRACT_TEST_DRIVER gesetzt,
/// liest die App aus dieser Datei Befehle und erzeugt daraus Mausereignisse für ihre
/// eigenen Fenster. Koordinaten: global, Ursprung oben links (wie `screencapture`).
///   click X Y | drag X1 Y1 X2 Y2 | esc | menu | snapshot PFAD | drop PFAD[|PFAD…] | format FMT | quit
/// Im normalen Betrieb ist der Treiber aus.
final class TestDriver {
    static private(set) var isActive = false
    private let path: String
    private var timer: Timer?
    private let menuProvider: () -> NSMenu
    private let stateProvider: () -> String
    private let model: ExtractModel

    init?(model: ExtractModel, menu: @escaping () -> NSMenu, state: @escaping () -> String) {
        self.model = model
        guard let path = ProcessInfo.processInfo.environment["AUDIOEXTRACT_TEST_DRIVER"] else { return nil }
        self.path = path
        menuProvider = menu
        stateProvider = state
        TestDriver.isActive = true
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.poll() }
        log("driver ready")
    }

    private func log(_ text: String) {
        print("[test]", text)
        fflush(stdout)
    }

    private func poll() {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8), !text.isEmpty else { return }
        try? "".write(toFile: path, atomically: true, encoding: .utf8)
        for line in text.split(separator: "\n") { run(line.split(separator: " ").map(String.init)) }
    }

    private func screenPoint(_ x: String, _ y: String) -> NSPoint {
        NSPoint(x: Double(x) ?? 0, y: NSScreen.screens[0].frame.maxY - (Double(y) ?? 0))
    }

    private func window(at point: NSPoint) -> NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.frame.contains(point) }
    }

    private func mouse(_ type: NSEvent.EventType, _ location: NSPoint, _ window: NSWindow?) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func run(_ cmd: [String]) {
        log("> " + cmd.joined(separator: " "))
        switch cmd.first {
        case "click" where cmd.count == 3:
            let p = screenPoint(cmd[1], cmd[2])
            guard let w = window(at: p) else { return log("no window at point") }
            let local = w.convertPoint(fromScreen: p)
            NSApp.postEvent(mouse(.leftMouseUp, local, w), atStart: false)
            w.sendEvent(mouse(.leftMouseDown, local, w))
        case "drag" where cmd.count == 5:
            let a = screenPoint(cmd[1], cmd[2]), b = screenPoint(cmd[3], cmd[4])
            guard let w = window(at: a) else { return log("no window at point") }
            for i in 1...10 {
                let f = Double(i) / 10
                NSApp.postEvent(mouse(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f), nil), atStart: false)
            }
            NSApp.postEvent(mouse(.leftMouseUp, b, nil), atStart: false)
            w.sendEvent(mouse(.leftMouseDown, w.convertPoint(fromScreen: a), w))
        case "esc":
            let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: 0, context: nil, characters: "\u{1b}",
                                       charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
            NSApp.windows.first { $0 is PanelWindow && $0.isVisible }?.keyDown(with: key)
        case "menu":
            for item in menuProvider().items {
                log(item.isSeparatorItem ? "---" : "\(item.state == .on ? "✓" : " ") \(item.title)")
            }
        case "snapshot" where cmd.count == 2:
            // Rendert alle sichtbaren eigenen Fenster in PNG-Dateien (<pfad>-<n>.png).
            for (i, w) in NSApp.windows.filter({ $0.isVisible }).enumerated() {
                guard let view = w.contentView,
                      let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
                                                 pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0) else { continue }
                rep.size = view.bounds.size // 2x (Retina)
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(cmd[1])-\(i).png"))
            }
        case "drop" where cmd.count >= 2:
            // Gleicher Weg wie echtes Drag & Drop. Mehrere Pfade mit | trennen.
            let paths = cmd.dropFirst().joined(separator: " ").split(separator: "|").map(String.init)
            model.enqueue(paths.map { URL(fileURLWithPath: $0) })
        case "format" where cmd.count == 2:
            if let f = OutputFormat(rawValue: cmd[1]) { model.format = f }
        case "quit":
            NSApp.terminate(nil)
        default:
            break
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            self.log("state " + self.stateProvider())
        }
    }
}
