// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import ServiceManagement
import SwiftUI

@main enum Main {
    static func main() {
        if CommandLine.arguments.contains("--helper") { Helper.run() }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshots"), i + 1 < CommandLine.arguments.count {
            MainActor.assumeIsolated { Snapshots.write(to: CommandLine.arguments[i + 1]) }
        } else if let i = CommandLine.arguments.firstIndex(of: "--format"), i + 3 < CommandLine.arguments.count {
            let a = CommandLine.arguments
            Task { @MainActor in
                guard let d = await Formatter.info(a[i + 1]), let f = DiskFormat(rawValue: a[i + 3]) else { print("disco ou formato inválido"); exit(2) }
                do { try await Formatter.format(d, name: a[i + 2], as: f) { print("…", $0) }; print("ok"); exit(0) }
                catch { print("erro:", error.localizedDescription); exit(1) }
            }
            RunLoop.main.run()
        } else if let i = CommandLine.arguments.firstIndex(of: "--disk"), i + 2 < CommandLine.arguments.count {
            let a = CommandLine.arguments
            Task { @MainActor in await DiskCommand.run(a[i + 1], a[i + 2]) }
            RunLoop.main.run()
        } else if CommandLine.arguments.contains("--selftest") {
            Task { @MainActor in await SelfTest.run() }
            RunLoop.main.run()
        } else if let bad = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("--") && $0 != "--open-format" && $0 != "--engines" }) {
            // Um comando de teste mal escrito nunca deve abrir uma segunda cópia da app.
            print("Argumento desconhecido ou incompleto:", bad); exit(2)
        } else { AkhethApp.main() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static let deps = Dependencies()
    @MainActor static let volumes = Volumes()
    private static var window: NSWindow?
    private static var formatWindow: NSWindow?

    @MainActor static func showFormat() {
        if formatWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: FormatView()))
            w.title = "Formatar disco"; w.styleMask = [.titled, .closable]; w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 500, height: 430)); w.center()
            formatWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        formatWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        // Uma só cópia do Akheth de cada vez: duas poderiam disputar os mesmos discos.
        let me = NSRunningApplication.current
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .contains(where: { $0 != me && !$0.isTerminated }) { NSApp.terminate(nil); return }
        LoginItem.ensureDefault()
        Task { @MainActor in
            Self.volumes.start()
            await Self.deps.checkLocal()
            await Self.volumes.adoptRunning()
            if !Self.deps.ready { Self.showSetup() }
            if CommandLine.arguments.contains("--open-format") { Self.showFormat() }
            await Self.deps.checkAll()
            if Self.deps.appUpdate != nil || Self.deps.fuseHasUpdate { Self.showSetup() }
        }
    }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Task { @MainActor in Self.showSetup(); await Self.deps.checkAll() }
        return true
    }
    @MainActor static func showSetup() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SetupView(deps: deps) { window?.close() }))
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.title = "Akheth"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false; w.isMovableByWindowBackground = true
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// O Akheth abre sempre ao iniciar sessão: é o comportamento da app, não uma opção.
enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { Log.note("arranque com o Mac: \(error.localizedDescription)") }
    }
    static func ensureDefault() {
        if SMAppService.mainApp.status != .enabled { set(true) }
    }
}

struct AkhethApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        MenuBarExtra { MenuView(deps: AppDelegate.deps, volumes: AppDelegate.volumes) } label: { Image(nsImage: Glyph.menuBar) }
            .menuBarExtraStyle(.window)
    }
}

enum Glyph {
    /// O próprio ícone da app, a cores, um pouco ampliado para encher a altura da barra.
    static let menuBar: NSImage = {
        let src = NSImage(named: "Akheth") ?? NSApplication.shared.applicationIconImage ?? NSImage()
        let i = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { r in
            src.draw(in: r.insetBy(dx: -2, dy: -2)); return true
        }
        i.accessibilityDescription = "Akheth"
        return i
    }()
}

struct MenuView: View {
    @ObservedObject var deps: Dependencies
    @ObservedObject var volumes: Volumes

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Akheth").font(.headline)
            if !deps.ready && deps.engine != .checking {
                Button { AppDelegate.showSetup() } label: { Label("Falta concluir a instalação", systemImage: "exclamationmark.circle.fill") }
            }
            if volumes.list.isEmpty { Text("Nenhum disco NTFS ligado.").foregroundStyle(.secondary) }
            ForEach(volumes.list) { row($0) }
            if let e = volumes.error { Text(e).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            if let n = volumes.notice { Text(n).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Divider()
            HStack {
                Button("Formatar…") { AppDelegate.showFormat() }
                Button("Estado…") { AppDelegate.showSetup(); Task { await deps.checkAll() } }
                Spacer()
                Button("Sair") { NSApp.terminate(nil) }
            }
        }
        .padding(14).frame(width: 380)
        .onAppear { volumes.refresh() }
    }

    private func row(_ v: Volume) -> some View {
        HStack {
            Image(systemName: v.isImage ? "opticaldiscdrive" : "externaldrive").font(.title3)
            VStack(alignment: .leading) {
                Text(v.name).lineLimit(1)
                Text("\(v.size.formatted(.byteCount(style: .file))) · " + (v.mountPoint == nil ? "Não montado" : v.writable ? "Leitura e escrita" : "Só leitura"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if volumes.busy.contains(v.id) { ProgressView().controlSize(.small) } else {
                if !v.isImage && !v.writable { Button("Ativar escrita") { Task { await volumes.mountDisk(v) } }.disabled(!deps.ready) }
                if let m = v.mountPoint {
                    Button { NSWorkspace.shared.open(URL(fileURLWithPath: m)) } label: { Image(systemName: "folder") }.help("Abrir no Finder").accessibilityLabel("Abrir no Finder")
                }
                Button { Task { await volumes.eject(v) } } label: { Image(systemName: "eject") }.help("Ejetar").accessibilityLabel("Ejetar")
                if !v.isImage {
                    Menu {
                        Button("Verificar e reparar") { Task { await volumes.repair(v) } }.disabled(!deps.ready)
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help("Mais opções").accessibilityLabel("Mais opções")
                }
            }
        }
    }
}
