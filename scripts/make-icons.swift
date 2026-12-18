// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
// Uso: swift scripts/make-icons.swift   → icons/*.png, icons/propostas.png e, para o ícone escolhido, Resources/Akheth.icns
import AppKit
let names = ["Horizonte", "DoisMundos", "Portal", "Disco"]
let labels = ["1 · Horizonte", "2 · Dois Mundos", "3 · Portal", "4 · Disco"]
let chosen = ProcessInfo.processInfo.environment["ICON"] ?? "DoisMundos"
func load(_ n: String) -> NSImage { NSImage(contentsOfFile: "icons/src/AppIcon-\(n).svg")! }
func png(_ w: Int, _ h: Int, _ path: String, _ draw: () -> Void) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    draw(); NSGraphicsContext.restoreGraphicsState()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
for n in names { png(1024, 1024, "icons/AppIcon-\(n).png") { load(n).draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024)) } }
png(1840, 1240, "icons/propostas.png") {
    for (row, bg) in [NSColor(white: 0.96, alpha: 1), NSColor(white: 0.13, alpha: 1)].enumerated() {
        let y = row == 0 ? 620 : 0
        bg.setFill(); NSRect(x: 0, y: y, width: 1840, height: 620).fill()
        for (i, n) in names.enumerated() {
            let x = 40 + i * 445; let img = load(n)
            img.draw(in: NSRect(x: x, y: y + 170, width: 420, height: 420))
            for (dx, s) in [(90, 96), (210, 64), (296, 32)] { load(n).draw(in: NSRect(x: x + dx, y: y + 75, width: s, height: s)) }
            (labels[i] as NSString).draw(at: NSPoint(x: x + 45, y: y + 22), withAttributes: [
                .font: NSFont.systemFont(ofSize: 28, weight: .semibold), .foregroundColor: row == 0 ? NSColor.black : NSColor.white])
        }
    }
}
let set = NSTemporaryDirectory() + "Akheth-\(UUID().uuidString).iconset"
try! FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] { for k in [1, 2] {
    png(s * k, s * k, "\(set)/icon_\(s)x\(s)\(k == 2 ? "@2x" : "").png") { load(chosen).draw(in: NSRect(x: 0, y: 0, width: s * k, height: s * k)) } } }
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set, "-o", "Resources/Akheth.icns"]
try! p.run(); p.waitUntilExit(); exit(p.terminationStatus)
