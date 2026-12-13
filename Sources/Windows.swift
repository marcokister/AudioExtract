import AppKit
import SwiftUI

/// Verfolgt einen Mausklick: Bewegt sich die Maus mehr als ein paar Pixel, wird das Fenster
/// verschoben (`onMoved`), sonst gilt es als Klick (`onClick` mit Klickposition im Fenster).
func trackClickOrDrag(in window: NSWindow, event: NSEvent,
                      onMoved: () -> Void, onClick: (NSPoint) -> Void) {
    // Echte Mausereignisse: globale Mausposition. Synthetische Ereignisse des Testtreibers
    // tragen ihre Bildschirmposition selbst (Fenster = nil).
    let startMouse = TestDriver.isActive ? window.convertPoint(toScreen: event.locationInWindow) : NSEvent.mouseLocation
    let startOrigin = window.frame.origin
    let clickPoint = event.locationInWindow
    var dragging = false
    while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
        if next.type == .leftMouseUp { break }
        let now = (TestDriver.isActive && next.window == nil) ? next.locationInWindow : NSEvent.mouseLocation
        let dx = now.x - startMouse.x, dy = now.y - startMouse.y
        if !dragging && hypot(dx, dy) > 3 { dragging = true }
        if dragging { window.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)) }
    }
    if dragging { onMoved() } else { onClick(clickPoint) }
}

/// Gemeinsame Grundeinstellungen: schwebt über allen Fenstern, auf allen Spaces,
/// auch über Vollbild-Apps, und stiehlt anderen Apps nicht den Fokus.
class FloatingPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        isMovable = false // Verschieben machen wir selbst (Klick vs. Ziehen).
    }
}

/// Der kleine runde Punkt.
final class DotWindow: FloatingPanel {
    var onClick: (() -> Void)?
    var onMoved: (() -> Void)?
    var contextMenu: (() -> NSMenu)?

    init(model: ExtractModel) {
        super.init(size: NSSize(width: Layout.dotSize, height: Layout.dotSize))
        let host = DropHostingView(rootView: LiveDot(model: model), model: model)
        host.frame = NSRect(x: 0, y: 0, width: Layout.dotSize, height: Layout.dotSize)
        contentView = host
        host.toolTip = "AudioExtract – Videos hierher ziehen. Klicken: Format wählen, ziehen: verschieben"
    }

    override var canBecomeKey: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown where event.modifierFlags.contains(.control):
            showContextMenu(event)
        case .leftMouseDown:
            trackClickOrDrag(in: self, event: event, onMoved: { onMoved?() }, onClick: { _ in onClick?() })
        case .rightMouseDown:
            showContextMenu(event)
        default:
            super.sendEvent(event)
        }
    }

    private func showContextMenu(_ event: NSEvent) {
        guard let menu = contextMenu?(), let view = contentView else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }
}

/// Das kompakte Auswahlfenster.
final class PanelWindow: FloatingPanel {
    var onCollapse: (() -> Void)?
    var onMoved: (() -> Void)?
    private let host: NSView

    init(model: ExtractModel, loginItem: LoginItem, settings: PanelSettings) {
        let hosting = DropHostingView(rootView: PanelView(model: model, hover: HoverModel(), settings: settings, loginItem: loginItem),
                                      model: model)
        host = hosting
        let size = hosting.fittingSize
        super.init(size: size)

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.masksToBounds = true
        effect.autoresizingMask = [.width, .height]
        hosting.frame = effect.bounds
        hosting.autoresizingMask = [.width, .height]
        effect.addSubview(hosting)
        contentView = effect
        alphaValue = settings.opacity
    }

    override var canBecomeKey: Bool { true }

    /// Position des Punktes in der Kopfzeile (Bildschirmkoordinaten, linke untere Ecke).
    var headerDotOrigin: NSPoint {
        NSPoint(x: frame.minX + Layout.padding, y: frame.maxY - Layout.padding - Layout.dotSize)
    }

    /// Passt die Höhe an den Inhalt an; die obere linke Ecke bleibt stehen.
    func fitToContent() {
        let size = host.fittingSize
        guard size != frame.size else { return }
        let top = frame.maxY
        setFrame(NSRect(x: frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown { makeKey() } // damit Esc ankommt
        if event.type == .leftMouseDown, event.locationInWindow.y >= frame.height - Layout.headerHeight {
            trackClickOrDrag(in: self, event: event, onMoved: { onMoved?() }, onClick: { point in
                // Klick auf den Punkt (mit etwas Toleranz) klappt zu.
                if point.x <= Layout.padding + Layout.dotSize + 6 { onCollapse?() }
            })
            return
        }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onCollapse?() } else { super.keyDown(with: event) } // Esc
    }

    override func cancelOperation(_ sender: Any?) { onCollapse?() } // Esc über die Responder-Kette
}

/// Reagiert schon auf den ersten Klick, auch wenn das Fenster nicht aktiv ist,
/// und nimmt per Drag & Drop abgelegte Dateien an.
final class DropHostingView<Content: View>: NSHostingView<Content> {
    private weak var model: ExtractModel?

    init(rootView: Content, model: ExtractModel) {
        self.model = model
        super.init(rootView: rootView)
        registerForDraggedTypes([.fileURL])
    }

    required init(rootView: Content) {
        super.init(rootView: rootView)
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                            options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard model != nil, !fileURLs(sender).isEmpty else { return [] }
        model?.dropTargeted = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        model?.dropTargeted == true ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { model?.dropTargeted = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        model?.dropTargeted = false
        let urls = fileURLs(sender)
        guard let model, !urls.isEmpty else { return false }
        model.enqueue(urls)
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) { model?.dropTargeted = false }
}
