import AppKit

/// Position des Punktes relativ zu einem bestimmten Bildschirm: Abstand zur nächstgelegenen
/// waagrechten und senkrechten Kante. So bleibt der Punkt z. B. "rechts oben unter der
/// Menüleiste", auch wenn sich Auflösung oder Bildschirm-Anordnung ändern.
struct Placement: Codable, Equatable {
    var display: String   // UUID des Bildschirms
    var fromRight: Bool
    var fromTop: Bool
    var dx: Double
    var dy: Double
}

extension NSScreen {
    /// Dauerhafte Kennung des Bildschirms (bleibt beim Aus-/Einschalten gleich).
    var displayUUID: String {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, uuid) as String? else { return localizedName }
        return string
    }
}

/// Merkt sich pro Bildschirm, wo der Benutzer den Punkt zuletzt abgelegt hat.
/// Bildschirmwechsel verändern nur die angezeigte Position, nie die gemerkte.
final class PlacementStore {
    private let defaults: UserDefaults
    private let size: CGFloat
    private(set) var placements: [String: Placement] = [:]
    private(set) var lastDisplay: String?

    init(defaults: UserDefaults = .standard, size: CGFloat) {
        self.defaults = defaults
        self.size = size
        if let data = defaults.data(forKey: "placements"),
           let decoded = try? JSONDecoder().decode([String: Placement].self, from: data) {
            placements = decoded
        }
        lastDisplay = defaults.string(forKey: "lastDisplay")
    }

    var isEmpty: Bool { placements.isEmpty }

    /// Der Benutzer hat den Punkt bei `origin` abgelegt.
    func remember(_ origin: NSPoint) {
        guard let screen = Self.screen(for: NSRect(origin: origin, size: NSSize(width: size, height: size))) else { return }
        let p = placement(for: origin, on: screen)
        placements[p.display] = p
        lastDisplay = p.display
        if let data = try? JSONEncoder().encode(placements) { defaults.set(data, forKey: "placements") }
        defaults.set(lastDisplay, forKey: "lastDisplay")
    }

    func reset() {
        placements = [:]
        lastDisplay = nil
        defaults.removeObject(forKey: "placements")
        defaults.removeObject(forKey: "lastDisplay")
    }

    /// Position für die aktuelle Bildschirm-Konfiguration, oder nil, wenn nichts gemerkt ist.
    func resolve() -> NSPoint? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }
        // 1. Der Bildschirm, auf dem zuletzt abgelegt wurde, ist da.
        if let last = lastDisplay, let p = placements[last], let s = screens.first(where: { $0.displayUUID == last }) {
            return point(for: p, on: s)
        }
        // 2. Für einen anderen vorhandenen Bildschirm gibt es eine gemerkte Position.
        for s in screens { if let p = placements[s.displayUUID] { return point(for: p, on: s) } }
        // 3. Gemerkten Abstand zur Ecke auf den Hauptbildschirm übertragen.
        if let last = lastDisplay, let p = placements[last], let s = NSScreen.main ?? screens.first {
            return point(for: p, on: s)
        }
        return nil
    }

    private func placement(for origin: NSPoint, on screen: NSScreen) -> Placement {
        Self.placement(for: origin, in: screen.visibleFrame, display: screen.displayUUID, size: size)
    }

    private func point(for p: Placement, on screen: NSScreen) -> NSPoint {
        Self.point(for: p, in: screen.visibleFrame, size: size)
    }

    static func placement(for origin: NSPoint, in v: NSRect, display: String, size: CGFloat) -> Placement {
        let fromRight = origin.x + size / 2 > v.midX
        let fromTop = origin.y + size / 2 > v.midY
        return Placement(display: display, fromRight: fromRight, fromTop: fromTop,
                         dx: fromRight ? v.maxX - (origin.x + size) : origin.x - v.minX,
                         dy: fromTop ? v.maxY - (origin.y + size) : origin.y - v.minY)
    }

    static func point(for p: Placement, in v: NSRect, size: CGFloat) -> NSPoint {
        let x = p.fromRight ? v.maxX - size - p.dx : v.minX + p.dx
        let y = p.fromTop ? v.maxY - size - p.dy : v.minY + p.dy
        return NSPoint(x: min(max(x, v.minX), v.maxX - size), y: min(max(y, v.minY), v.maxY - size))
    }

    /// Bildschirm mit der größten Überlappung.
    static func screen(for rect: NSRect) -> NSScreen? {
        NSScreen.screens.max { a, b in
            let ia = a.frame.intersection(rect), ib = b.frame.intersection(rect)
            return ia.width * ia.height < ib.width * ib.height
        }.flatMap { $0.frame.intersects(rect) ? $0 : nil }
    }
}
