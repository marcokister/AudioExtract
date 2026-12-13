import AppKit

// Zeichnet das App-Symbol (1024x1024 PNG) im Stil des schwebenden Punktes:
// roter Ring, Download-Pfeil über einer Wellenform.
// Aufruf: make_icon <ausgabe.png>
let size: CGFloat = 1024
let amber = NSColor(calibratedRed: 1.00, green: 0.62, blue: 0.28, alpha: 1)
let red = NSColor(calibratedRed: 1.00, green: 0.27, blue: 0.25, alpha: 1)
let crimson = NSColor(calibratedRed: 0.84, green: 0.08, blue: 0.27, alpha: 1)
let rose = NSColor(calibratedRed: 1.00, green: 0.38, blue: 0.52, alpha: 1)
let light = NSColor(calibratedRed: 1.00, green: 0.80, blue: 0.62, alpha: 1)

let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
// Dunkler, abgerundeter Hintergrund
let bgRect = NSRect(x: 100, y: 100, width: 824, height: 824)
NSGradient(colors: [NSColor(calibratedRed: 0.30, green: 0.08, blue: 0.11, alpha: 1),
                    NSColor(calibratedRed: 0.09, green: 0.02, blue: 0.04, alpha: 1)])!
    .draw(in: NSBezierPath(roundedRect: bgRect, xRadius: 185, yRadius: 185), angle: -90)
// Farbverlaufs-Ring
let ringRect = NSRect(x: 232, y: 232, width: 560, height: 560)
let ring = NSBezierPath(ovalIn: ringRect)
ring.append(NSBezierPath(ovalIn: ringRect.insetBy(dx: 48, dy: 48)).reversed)
NSGradient(colors: [amber, red, crimson, rose])!.draw(in: ring, angle: -45)

let glyphs = NSBezierPath()
// Wellenform-Balken (unten)
let heights: [CGFloat] = [0.3, 0.6, 0.9, 1.0, 0.75, 0.95, 0.55, 0.3]
let barW: CGFloat = 26, gap: CGFloat = 16, maxH: CGFloat = 190, waveCenter: CGFloat = 425
let total = CGFloat(heights.count) * barW + CGFloat(heights.count - 1) * gap
for (i, h) in heights.enumerated() {
    let height = maxH * h
    glyphs.append(NSBezierPath(roundedRect: NSRect(x: size / 2 - total / 2 + CGFloat(i) * (barW + gap),
                                                  y: waveCenter - height / 2, width: barW, height: height),
                               xRadius: barW / 2, yRadius: barW / 2))
}
// Download-Pfeil (oben)
let shaftW: CGFloat = 40, top: CGFloat = 690, tip: CGFloat = 545, headW: CGFloat = 150, headH: CGFloat = 80
glyphs.append(NSBezierPath(roundedRect: NSRect(x: size / 2 - shaftW / 2, y: tip + headH - 10, width: shaftW,
                                               height: top - tip - headH + 10), xRadius: shaftW / 2, yRadius: shaftW / 2))
let head = NSBezierPath()
// gegen den Uhrzeigersinn wie die Rechtecke, damit sich Schaft und Spitze nicht auslöschen
head.move(to: NSPoint(x: size / 2 - headW / 2, y: tip + headH))
head.line(to: NSPoint(x: size / 2, y: tip))
head.line(to: NSPoint(x: size / 2 + headW / 2, y: tip + headH))
head.close()
head.lineJoinStyle = .round
glyphs.append(head)
glyphs.windingRule = .nonZero
NSGradient(colors: [red, amber, light])!.draw(in: glyphs, angle: 90)
image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
