import AppKit
import ServiceManagement
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = ExtractModel()
    private let settings = PanelSettings()
    private let loginItem = LoginItem()
    private var dotWindow: DotWindow!
    private var panelWindow: PanelWindow!
    private var statusItem: NSStatusItem!
    private let defaults = UserDefaults.standard

    private enum Key {
        static let anchorX = "dotX", anchorY = "dotY", isOpen = "panelOpen", floatingVisible = "floatingVisible"
    }

    /// Linke untere Ecke des Punktes in Bildschirmkoordinaten.
    private var anchor = NSPoint.zero
    private var isOpen = false
    private var floatingVisible = true
    private var testDriver: TestDriver?
    private lazy var placements = PlacementStore(defaults: defaults, size: Layout.dotSize)

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [Key.floatingVisible: true, Key.isOpen: false])
        floatingVisible = defaults.bool(forKey: Key.floatingVisible)
        isOpen = defaults.bool(forKey: Key.isOpen)
        if placements.isEmpty, defaults.object(forKey: Key.anchorX) != nil {
            // Ältere Version: absolute Position übernehmen und als Bildschirm-Position merken.
            let old = validated(NSPoint(x: defaults.double(forKey: Key.anchorX), y: defaults.double(forKey: Key.anchorY)))
            placements.remember(old)
        }
        anchor = placements.resolve() ?? defaultAnchor()

        dotWindow = DotWindow(model: model)
        dotWindow.alphaValue = settings.opacity
        dotWindow.onClick = { [weak self] in self?.setOpen(true) }
        dotWindow.onMoved = { [weak self] in
            guard let self else { return }
            self.anchor = self.validated(self.dotWindow.frame.origin)
            self.dotWindow.setFrameOrigin(self.anchor)
            self.placements.remember(self.anchor)
            self.save()
        }
        dotWindow.contextMenu = { [weak self] in self?.buildMenu() ?? NSMenu() }

        panelWindow = PanelWindow(model: model, loginItem: loginItem, settings: settings)
        settings.onChange = { [weak self] value in
            self?.panelWindow.alphaValue = value
            self?.dotWindow.alphaValue = value
        }
        panelWindow.onCollapse = { [weak self] in self?.setOpen(false) }
        panelWindow.onMoved = { [weak self] in
            guard let self else { return }
            // Wer das Fenster verschiebt, nimmt den Punkt mit.
            self.anchor = self.panelWindow.headerDotOrigin
            self.placements.remember(self.anchor)
            self.save()
        }

        model.onErrors = { [weak self] errors in self?.showErrors(errors) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: "AudioExtract")
        statusItem.button?.image?.isTemplate = true
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            // Bildschirm an/aus/umgesteckt: Position neu aus der gemerkten Platzierung berechnen.
            // macOS meldet Änderungen oft in mehreren Schritten, daher kurz danach noch einmal.
            self?.applyScreenChange()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self?.applyScreenChange() }
        }

        updateWindows()

        testDriver = TestDriver(model: model, menu: { [weak self] in self?.buildMenu() ?? NSMenu() }) { [weak self] in
            guard let self else { return "" }
            func r(_ f: NSRect) -> String { "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))" }
            return "open=\(self.isOpen) dotVisible=\(self.dotWindow.isVisible) panelVisible=\(self.panelWindow.isVisible) "
                + "anchor=\(Int(self.anchor.x)),\(Int(self.anchor.y)) dot=\(r(self.dotWindow.frame)) panel=\(r(self.panelWindow.frame)) "
                + "format=\(self.model.format.rawValue) phase=\(self.model.phase) message=\(self.model.message)"
        }
    }

    // MARK: - Fenster

    private func applyScreenChange() {
        guard !NSScreen.screens.isEmpty else { return } // z. B. Deckel zu und Monitor aus
        anchor = placements.resolve() ?? validated(anchor)
        updateWindows()
    }

    private func setOpen(_ open: Bool) {
        isOpen = open
        save()
        updateWindows()
    }

    private func updateWindows() {
        guard floatingVisible else {
            dotWindow.orderOut(nil)
            panelWindow.orderOut(nil)
            return
        }
        if isOpen {
            loginItem.refresh() // könnte in den Systemeinstellungen geändert worden sein
            panelWindow.fitToContent()
            panelWindow.setFrameOrigin(panelOrigin(for: panelWindow.frame.size))
            panelWindow.orderFrontRegardless()
            panelWindow.makeKey() // nicht-aktivierendes Panel: nimmt Tasten (Esc) an, ohne die App zu aktivieren
            dotWindow.orderOut(nil)
        } else {
            panelWindow.orderOut(nil)
            dotWindow.setFrameOrigin(anchor)
            dotWindow.orderFrontRegardless()
        }
    }

    /// Das Fenster öffnet so, dass sein Kopfzeilen-Punkt genau auf dem schwebenden Punkt liegt
    /// (bleibt dabei aber vollständig auf dem Bildschirm).
    private func panelOrigin(for size: NSSize) -> NSPoint {
        var frame = NSRect(x: anchor.x - Layout.padding,
                           y: anchor.y + Layout.dotSize + Layout.padding - size.height,
                           width: size.width, height: size.height)
        guard let visible = screen(containing: anchor)?.visibleFrame else { return frame.origin }
        frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        return frame.origin
    }

    private func screen(containing point: NSPoint) -> NSScreen? {
        let rect = NSRect(origin: point, size: NSSize(width: Layout.dotSize, height: Layout.dotSize))
        return PlacementStore.screen(for: rect) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func defaultAnchor() -> NSPoint {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return NSPoint(x: 100, y: 100) }
        let visible = screen.visibleFrame
        return NSPoint(x: visible.maxX - 60, y: visible.maxY - 60)
    }

    /// Hält den Punkt sichtbar, z. B. wenn ein externer Monitor abgesteckt wurde.
    private func validated(_ point: NSPoint) -> NSPoint {
        let rect = NSRect(origin: point, size: NSSize(width: Layout.dotSize, height: Layout.dotSize))
        guard let screen = PlacementStore.screen(for: rect) else { return defaultAnchor() }
        let v = screen.visibleFrame
        return NSPoint(x: min(max(point.x, v.minX), v.maxX - Layout.dotSize),
                       y: min(max(point.y, v.minY), v.maxY - Layout.dotSize))
    }

    private func save() {
        defaults.set(Double(anchor.x), forKey: Key.anchorX)
        defaults.set(Double(anchor.y), forKey: Key.anchorY)
        defaults.set(isOpen, forKey: Key.isOpen)
        defaults.set(floatingVisible, forKey: Key.floatingVisible)
    }

    // MARK: - Menü (Menüleiste und Rechtsklick auf den Punkt)

    func menuNeedsUpdate(_ menu: NSMenu) {
        fill(menu)
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        fill(menu)
        return menu
    }

    private func fill(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        let choose = NSMenuItem(title: "Videos auswählen …", action: #selector(chooseFiles), keyEquivalent: "o")
        choose.target = self
        menu.addItem(choose)
        if let url = model.lastOutput {
            let reveal = NSMenuItem(title: "Im Finder zeigen: \(url.lastPathComponent)", action: #selector(revealLast), keyEquivalent: "")
            reveal.target = self
            menu.addItem(reveal)
        }
        menu.addItem(.separator())

        let header = NSMenuItem(title: "Ausgabeformat", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for (i, format) in OutputFormat.allCases.enumerated() {
            let item = NSMenuItem(title: "\(format.title)  (\(format.detail))", action: #selector(selectFormat(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.state = model.format == format ? .on : .off
            item.isEnabled = format.isAvailable
            item.indentationLevel = 1
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let floating = NSMenuItem(title: "Schwebenden Punkt anzeigen", action: #selector(toggleFloating), keyEquivalent: "")
        floating.target = self
        floating.state = floatingVisible ? .on : .off
        menu.addItem(floating)

        let login = NSMenuItem(title: "Beim Anmelden starten", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        loginItem.refresh()
        login.state = loginItem.enabled ? .on : .off
        menu.addItem(login)

        let reset = NSMenuItem(title: "Punkt-Position zurücksetzen", action: #selector(resetPosition), keyEquivalent: "")
        reset.target = self
        menu.addItem(reset)

        menu.addItem(.separator())
        let about = NSMenuItem(title: "Über AudioExtract", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        let quit = NSMenuItem(title: "AudioExtract beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func selectFormat(_ sender: NSMenuItem) {
        model.format = OutputFormat.allCases[sender.tag]
    }

    @objc private func revealLast() { model.revealLast() }

    @objc private func chooseFiles() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Videos auswählen"
        panel.prompt = "Audio extrahieren"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .audiovisualContent]
        if panel.runModal() == .OK { model.enqueue(panel.urls) }
    }

    private func showErrors(_ errors: [(String, String)]) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = errors.count == 1 ? "Audio konnte nicht extrahiert werden"
                                              : "\(errors.count) Dateien konnten nicht verarbeitet werden"
        alert.informativeText = errors.prefix(10).map { "\($0.0): \($0.1)" }.joined(separator: "\n\n")
            + (errors.count > 10 ? "\n\n… und \(errors.count - 10) weitere" : "")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func toggleFloating() {
        floatingVisible.toggle()
        save()
        updateWindows()
    }

    @objc private func resetPosition() {
        placements.reset()
        anchor = defaultAnchor()
        placements.remember(anchor)
        floatingVisible = true
        save()
        updateWindows()
    }

    @objc private func toggleLogin() {
        loginItem.toggle()
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: "Tonspur aus Videos per Drag & Drop extrahieren.")
        ])
    }
}
