// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import AppKit
import SwiftUI

/// Ícone da app à escolha, como nas outras apps: o plano (o original, o do pacote), o relevo em pedra, ou uma imagem do utilizador.
/// Aplica-se à app a correr, ao ícone da barra de menus e ao pacote .app no disco (ícone personalizado do Finder, ao lado do
/// conteúdo assinado: o executável e a assinatura não mudam, por isso as autorizações do macOS mantêm-se).
@MainActor final class AppIcon: ObservableObject {
    static let shared = AppIcon()
    struct Option: Identifiable { let id: String; let title: String }
    static let original = "original", custom = "custom"
    static let bundled = [Option(id: original, title: "Plano (original)"), Option(id: "Relevo", title: "Relevo")]
    private static let key = "appIcon"
    @Published private(set) var current = UserDefaults.standard.string(forKey: AppIcon.key) ?? AppIcon.original
    /// O ícone da barra de menus acompanha a escolha.
    @Published private(set) var menuBar = AppIcon.glyph(nil)

    static var customURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Akheth/AppIcon-Custom.png")
    }
    var hasCustom: Bool { FileManager.default.fileExists(atPath: Self.customURL.path) }

    func image(for id: String) -> NSImage? {
        switch id {
        case Self.original: return NSImage(named: "Akheth")
        case Self.custom: return NSImage(contentsOf: Self.customURL)
        default: return Bundle.main.url(forResource: "AppIcon-\(id)", withExtension: "png", subdirectory: "icons").flatMap { NSImage(contentsOf: $0) }
        }
    }

    /// No arranque: põe o ícone escolhido e só mexe no pacote se for preciso (falta depois de uma atualização, ou sobra).
    func apply() {
        if image(for: current) == nil { current = Self.original }
        let chosen = image(for: current)
        if current != Self.original, let chosen { NSApp.applicationIconImage = chosen }
        menuBar = Self.glyph(current == Self.original ? nil : chosen)
        let wantsCustom = current != Self.original
        if wantsCustom != Self.bundleHasCustomIcon { applyToBundle(wantsCustom ? chosen : nil) }
    }

    func select(_ id: String) {
        guard let image = image(for: id) else { return }
        current = id; UserDefaults.standard.set(id, forKey: Self.key)
        NSApp.applicationIconImage = id == Self.original ? nil : image
        menuBar = Self.glyph(id == Self.original ? nil : image)
        applyToBundle(id == Self.original ? nil : image)
    }

    /// O ícone a cores, um pouco ampliado para encher a altura da barra. Sem escolha, usa o do pacote (com a versão pequena, sem moldura).
    static func glyph(_ image: NSImage?) -> NSImage {
        let src = image ?? NSImage(named: "Akheth") ?? NSApplication.shared.applicationIconImage ?? NSImage()
        let i = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { r in src.draw(in: r.insetBy(dx: -2, dy: -2)); return true }
        i.accessibilityDescription = "Akheth NTFS"
        return i
    }

    private static var bundleURL: URL? { Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main.bundleURL : nil }
    static var bundleHasCustomIcon: Bool { bundleURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Icon\r").path) } ?? false }
    private func applyToBundle(_ image: NSImage?) {
        guard let url = Self.bundleURL else { return }
        if NSWorkspace.shared.setIcon(image, forFile: url.path, options: []) { NSWorkspace.shared.noteFileSystemChanged(url.path) }
    }

    /// Usa uma imagem do utilizador: recorta ao centro, põe-na na grelha de ícones do macOS (corpo de 824 em 1024, cantos arredondados) e escolhe-a.
    @discardableResult func setCustom(from url: URL) -> Bool {
        guard let src = NSImage(contentsOf: url), src.size.width > 0, src.size.height > 0 else { return false }
        let side = 1024, body: CGFloat = 824, m = (CGFloat(side) - body) / 2
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let box = NSRect(x: m, y: m, width: body, height: body)
        NSBezierPath(roundedRect: box, xRadius: 185, yRadius: 185).addClip()
        let k = max(body / src.size.width, body / src.size.height), w = src.size.width * k, h = src.size.height * k
        src.draw(in: NSRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        do { try FileManager.default.createDirectory(at: Self.customURL.deletingLastPathComponent(), withIntermediateDirectories: true)
             try png.write(to: Self.customURL, options: .atomic) } catch { return false }
        select(Self.custom); return true
    }

    func pickCustom() {
        NSApp.activate(ignoringOtherApps: true)
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.message = "Escolhe uma imagem para o ícone do Akheth"
        if p.runModal() == .OK, let u = p.url, !setCustom(from: u) { NSSound.beep() }
    }
}

/// Menu «Ícone» da barra de menus.
struct IconMenu: View {
    @ObservedObject var icons = AppIcon.shared
    var body: some View {
        Menu("Ícone") {
            ForEach(AppIcon.bundled) { o in option(o.id, o.title) }
            if icons.hasCustom { option(AppIcon.custom, "A tua imagem") }
            Divider()
            Button("Escolher imagem…") { icons.pickCustom() }
        }
        .fixedSize()
    }
    private func option(_ id: String, _ title: String) -> some View {
        Button { icons.select(id) } label: {
            if icons.current == id { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}
