import AppKit

// Baut das Titelbild für Webseite/README aus Panel- und Punkt-Screenshot.
// compose <panel.png> <dot.png> <ausgabe.png>
let a = CommandLine.arguments
let panel = NSImage(contentsOfFile: a[1])!, dot = NSImage(contentsOfFile: a[2])!
let W: CGFloat = 1600, H: CGFloat = 1000
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGradient(colors: [NSColor(calibratedRed: 0.12, green: 0.03, blue: 0.06, alpha: 1),
                    NSColor(calibratedRed: 0.36, green: 0.07, blue: 0.13, alpha: 1)])!
    .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -35)
// Leichter Lichtschein
NSGradient(colors: [NSColor(calibratedRed: 1, green: 0.45, blue: 0.3, alpha: 0.18), .clear])!
    .draw(fromCenter: NSPoint(x: 1050, y: 560), radius: 0, toCenter: NSPoint(x: 1050, y: 560), radius: 650, options: [])

func drawShadowed(_ img: NSImage, in rect: NSRect, blur: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow(); s.shadowBlurRadius = blur; s.shadowOffset = NSSize(width: 0, height: -blur / 3)
    s.shadowColor = NSColor.black.withAlphaComponent(0.55); s.set()
    img.draw(in: rect)
    NSGraphicsContext.restoreGraphicsState()
}
// Panel (Screenshot ist 2x: 520 px breit) in 1,1-facher Größe der Pixel
let pw: CGFloat = 520 * 1.1, ph = pw * panel.size.height / panel.size.width
drawShadowed(panel, in: NSRect(x: 900, y: (H - ph) / 2, width: pw, height: ph), blur: 40)
// Punkt groß, mit Beschriftung
let ds: CGFloat = 160
drawShadowed(dot, in: NSRect(x: 330, y: H / 2 - ds / 2 + 40, width: ds, height: ds), blur: 30)

// Videodatei, die auf den Punkt gezogen wird
let file = NSRect(x: 170, y: H / 2 + 170, width: 92, height: 116)
NSGraphicsContext.saveGraphicsState()
let fs = NSShadow(); fs.shadowBlurRadius = 18; fs.shadowOffset = NSSize(width: 0, height: -6)
fs.shadowColor = NSColor.black.withAlphaComponent(0.5); fs.set()
NSColor(calibratedWhite: 0.95, alpha: 1).setFill()
NSBezierPath(roundedRect: file, xRadius: 12, yRadius: 12).fill()
NSGraphicsContext.restoreGraphicsState()
let play = NSBezierPath()
play.move(to: NSPoint(x: file.midX - 14, y: file.midY + 22)); play.line(to: NSPoint(x: file.midX - 14, y: file.midY - 10))
play.line(to: NSPoint(x: file.midX + 16, y: file.midY + 6)); play.close()
NSColor(calibratedRed: 0.84, green: 0.08, blue: 0.27, alpha: 1).setFill(); play.fill()
("Urlaub.mov" as NSString).draw(at: NSPoint(x: file.minX + 4, y: file.minY + 12),
    withAttributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.darkGray])
let drop = NSBezierPath(); drop.move(to: NSPoint(x: file.maxX + 10, y: file.minY + 10))
drop.curve(to: NSPoint(x: 360, y: H / 2 + 130), controlPoint1: NSPoint(x: 320, y: file.minY + 20), controlPoint2: NSPoint(x: 340, y: H / 2 + 170))
drop.lineWidth = 4; drop.setLineDash([10, 10], count: 2, phase: 0)
NSColor.white.withAlphaComponent(0.35).setStroke(); drop.stroke()

let para = NSMutableParagraphStyle(); para.alignment = .center
func text(_ s: String, _ size: CGFloat, _ y: CGFloat, _ alpha: CGFloat, weight: NSFont.Weight) {
    s.draw(in: NSRect(x: 110, y: y, width: 600, height: size * 1.5),
           withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
                            .foregroundColor: NSColor.white.withAlphaComponent(alpha), .paragraphStyle: para])
}
text("AudioExtract", 64, 290, 1, weight: .bold)
text("Video drauf ziehen, Ton ist fertig", 28, 240, 0.75, weight: .regular)
// Pfeil vom Punkt zum Panel
let arrow = NSBezierPath(); arrow.move(to: NSPoint(x: 530, y: H / 2 + 40)); arrow.curve(to: NSPoint(x: 860, y: H / 2 + 120),
    controlPoint1: NSPoint(x: 640, y: H / 2 + 160), controlPoint2: NSPoint(x: 760, y: H / 2 + 170))
arrow.lineWidth = 4; arrow.setLineDash([10, 10], count: 2, phase: 0)
NSColor.white.withAlphaComponent(0.35).setStroke(); arrow.stroke()
NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[3]))
