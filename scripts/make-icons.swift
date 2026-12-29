// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
// Uso: swift scripts/make-relevo.swift (gera icons/AppIcon-Relevo.png) e depois swift scripts/make-icons.swift
// Como no Toth: o ícone da app é o plano (cores do relevo, sem volume); o relevo em pedra é para o site, o README e a escolha de ícone.
// Gera icons/AppIcon-Plano.png, docs/brand/AkhethLogo.png e Resources/Akheth.icns (sem moldura nos tamanhos ≤ 64 px, para o desenho ficar maior).
import AppKit
let plano = NSImage(contentsOfFile: "icons/src/AppIcon-Plano.svg")!
let pequeno = NSImage(contentsOfFile: "icons/src/AppIcon-Pequeno.svg")!
guard let relevo = NSImage(contentsOfFile: "icons/AppIcon-Relevo.png") else { print("falta icons/AppIcon-Relevo.png: correr scripts/make-relevo.swift"); exit(1) }
func png(_ w: Int, _ h: Int, _ path: String, _ draw: () -> Void) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(); NSGraphicsContext.restoreGraphicsState()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
png(1024, 1024, "icons/AppIcon-Plano.png") { plano.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024)) }
png(512, 512, "docs/brand/AkhethLogo.png") { relevo.draw(in: NSRect(x: 0, y: 0, width: 512, height: 512)) }
let set = NSTemporaryDirectory() + "Akheth-\(UUID().uuidString).iconset"
try! FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] { for k in [1, 2] {
    let px = s * k, img = px <= 64 ? pequeno : plano
    png(px, px, "\(set)/icon_\(s)x\(s)\(k == 2 ? "@2x" : "").png") { img.draw(in: NSRect(x: 0, y: 0, width: px, height: px)) } } }
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set, "-o", "Resources/Akheth.icns"]
try! p.run(); p.waitUntilExit(); try? FileManager.default.removeItem(atPath: set); exit(p.terminationStatus)
