// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import AppKit

enum StepState: Equatable {
    case checking, ok, todo, waiting, failed(String)
    case working(String, Double?)
}

/// Estado das dependências. Verificado a cada abertura da app.
@MainActor final class Dependencies: ObservableObject {
    static let repo = "LestatPirate/akheth"
    /// A 5.5.0 traz a mitigação de um problema de corrupção do FSKit e a ejeção pelo Finder.
    static let minFuse = Version("5.5.0")
    static let fuseExtension = "io.macfuse.app.fsmodule.macfuse-local"

    @Published var engine: StepState = .checking
    @Published var fuse: StepState = .checking
    @Published var ext: StepState = .checking
    @Published var helper: StepState = .checking
    @Published var fuseInstalled: Version?
    @Published var fuseLatest: Release?
    @Published var appUpdate: Release?
    @Published var updateNote: String?
    @Published var rival: String?
    @Published var checkedOnce = false
    @Published var needsRestart = false

    var ready: Bool { engine == .ok && fuse == .ok && ext == .ok && helper == .ok }
    var doneCount: Int { [engine, fuse, ext, helper].filter { $0 == .ok }.count }
    var fuseHasUpdate: Bool {
        guard let i = fuseInstalled, let l = fuseLatest else { return false }
        return i < l.version
    }
    var busy: Bool {
        if case .working = fuse { return true }
        if case .working = helper { return true }
        return false
    }

    nonisolated static var appVersion: Version { Version(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0") }
    nonisolated static func tool(_ name: String) -> String { Bundle.main.resourceURL!.appendingPathComponent("engine/\(name)").path }

    func checkAll() async {
        guard !busy else { return }
        await checkLocal()
        updateNote = nil
        do { fuseLatest = try await GitHub.latest("macfuse/macfuse") }
        catch { updateNote = "Não foi possível procurar atualizações. Verifica a ligação à internet." }
        if let r = try? await GitHub.latest(Self.repo), Self.appVersion < r.version { appUpdate = r } else { appUpdate = nil }
        checkedOnce = true
    }

    /// Só o que está neste Mac, sem rede.
    func checkLocal() async {
        guard !busy else { return }
        let fm = FileManager.default
        engine = ["ntfs-3g", "ntfs-3g.probe", "mkntfs", "ntfsfix"].allSatisfy { fm.isExecutableFile(atPath: Self.tool($0)) }
            ? .ok : .failed("Falta o motor NTFS dentro da app. Descarrega o Akheth outra vez.")
        rival = [("Tuxera NTFS", "tuxera_ntfs.fs"), ("Paragon NTFS", "ufsd_NTFS.fs")]
            .first { fm.fileExists(atPath: "/Library/Filesystems/" + $0.1) }?.0
        fuseInstalled = Self.installedFuse()
        fuse = fuseInstalled.map { $0 >= Self.minFuse } == true ? .ok : .todo
        helper = Helper.installed ? .ok : .todo
        await checkExtension()
    }

    func installHelper() async {
        guard !busy else { return }
        helper = .working("A instalar. O macOS vai pedir a tua senha…", nil)
        do { try await Helper.install(); helper = Helper.installed ? .ok : .failed("A instalação não terminou.") }
        catch { helper = .failed(error.localizedDescription) }
        if helper == .ok { AppDelegate.volumes.refresh() }
    }

    /// A Apple não diz a outras apps se a extensão está ligada, por isso monta-se uma imagem NTFS minúscula e desmonta-se logo.
    /// O resultado fica guardado por versão do macFUSE; uma montagem falhada mais tarde apaga-o.
    func checkExtension() async {
        guard fuse == .ok, let v = fuseInstalled else { ext = .waiting; return }
        let key = "extensionOK-\(v)"
        if UserDefaults.standard.bool(forKey: key) { ext = .ok; needsRestart = false; return }
        switch await Self.trialMount() {
        case .ok: UserDefaults.standard.set(true, forKey: key); ext = .ok; needsRestart = false
        case .disabled: ext = .todo; needsRestart = false
        case .notFound: ext = .todo; needsRestart = true
        case .other(let t): ext = .failed(t)
        }
    }
    static func forgetExtension() { for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix("extensionOK-") { UserDefaults.standard.removeObject(forKey: k) } }

    enum Trial { case ok, disabled, notFound, other(String) }

    nonisolated static func trialMount() async -> Trial {
        let fm = FileManager.default
        let dir = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("io.github.lestatpirate.akheth")
        let img = dir.appendingPathComponent("teste.img"), log = dir.appendingPathComponent("teste.log")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: img.path) {
            fm.createFile(atPath: img.path, contents: nil)
            try? FileHandle(forWritingTo: img).truncate(atOffset: 8 << 20)
            let r = await Shell.run(tool("mkntfs"), ["-F", "-Q", "-q", "-L", "Akheth", img.path])
            guard r.status == 0 else { try? fm.removeItem(at: img); return .other("Não foi possível preparar o teste da extensão.") }
        }
        let mp = "/Volumes/Akheth teste " + UUID().uuidString.prefix(6)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool("ntfs-3g"))
        p.arguments = [img.path, mp, "-o", "backend=fskit,local,nobrowse,rdonly,volname=Akheth teste,no_detach"]
        fm.createFile(atPath: log.path, contents: nil)
        guard let out = try? FileHandle(forWritingTo: log) else { return .other("Não foi possível testar a extensão.") }
        p.standardOutput = out; p.standardError = out; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return .other("Não foi possível testar a extensão.") }
        defer { try? out.close() }
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(500))
            if await Shell.run("/sbin/mount", []).output.contains(" on \(mp) (") {
                _ = await Shell.run("/sbin/umount", [mp])
                for _ in 0..<20 where p.isRunning { try? await Task.sleep(for: .milliseconds(250)) }
                if p.isRunning { p.terminate() }
                return .ok
            }
            if !p.isRunning { break }
        }
        if p.isRunning { p.terminate() }
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        if text.contains("not enabled") { return .disabled }
        if text.contains("not found") { return .notFound }
        return .other("O teste da extensão falhou. " + (text.split(separator: "\n").last.map(String.init) ?? ""))
    }

    /// Pede ao macOS o diálogo normal de reiniciar (a pessoa ainda pode cancelar).
    func restartMac() {
        Task { _ = await Shell.run("/usr/bin/osascript", ["-e", "tell application \"loginwindow\" to «event aevtrrst»"]) }
    }

    func installFuse() async {
        guard !busy else { return }
        fuse = .working("A preparar…", nil)
        do {
            if fuseLatest == nil { fuseLatest = try await GitHub.latest("macfuse/macfuse") }
            guard let asset = fuseLatest?.assets.first(where: { $0.name.hasSuffix(".dmg") }) else { throw ShellError(message: "Não encontrei o instalador do macFUSE.") }
            let (dmg, _) = try await Downloader.fetch(asset) { p in Task { @MainActor in
                if case .working = self.fuse { self.fuse = .working("A descarregar… \(Int(p * 100)) %", p) }
            } }
            defer { try? FileManager.default.removeItem(at: dmg) }
            fuse = .working("A confirmar a assinatura…", nil)
            let pkg = try await Self.extractPackage(dmg)
            defer { try? FileManager.default.removeItem(at: pkg.deletingLastPathComponent()) }
            fuse = .working("Segue os passos na janela do Instalador da Apple.", nil)
            try await runInstaller(pkg)
            fuse = .checking
            await checkLocal()
            if fuse != .ok { fuse = .failed("A instalação não chegou ao fim. Podes tentar outra vez.") }
        } catch {
            fuse = .failed(error.localizedDescription)
        }
    }

    static func installedFuse() -> Version? {
        let info = NSDictionary(contentsOfFile: "/Library/Filesystems/macfuse.fs/Contents/Info.plist")
        return (info?["CFBundleShortVersionString"] as? String).map { Version($0) }
    }

    /// Tira o pacote do DMG e só o aceita com a assinatura do autor do macFUSE.
    static func extractPackage(_ dmg: URL) async throws -> URL {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("akheth-\(UUID().uuidString)")
        let mnt = dir.appendingPathComponent("m"), pkg = dir.appendingPathComponent("Install macFUSE.pkg")
        try fm.createDirectory(at: mnt, withIntermediateDirectories: true)
        do {
            let at = await Shell.run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mnt.path, dmg.path])
            guard at.status == 0 else { throw ShellError(message: "Não foi possível abrir o instalador do macFUSE.") }
            let copy = Result { try fm.copyItem(at: mnt.appendingPathComponent(pkg.lastPathComponent), to: pkg) }
            _ = await Shell.run("/usr/bin/hdiutil", ["detach", mnt.path])
            try copy.get()
            let sig = await Shell.run("/usr/sbin/pkgutil", ["--check-signature", pkg.path])
            guard sig.status == 0, sig.output.contains("issued by Apple for distribution"),
                  sig.output.contains(#/1\. Developer ID Installer: .*\(3T5GSNBU6W\)/#) else { throw ShellError(message: "A assinatura do macFUSE não é a esperada.") }
            return pkg
        } catch { try? fm.removeItem(at: dir); throw error }
    }

    /// O macOS não deixa outras apps substituírem /Library/Filesystems/macfuse.fs, nem como root; o Instalador da Apple pode.
    /// Espera até a versão mudar ou o Instalador fechar.
    private func runInstaller(_ pkg: URL) async throws {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        let app = try await NSWorkspace.shared.open([pkg], withApplicationAt: URL(fileURLWithPath: "/System/Library/CoreServices/Installer.app"), configuration: cfg)
        while !app.isTerminated { try await Task.sleep(for: .seconds(1)) }
    }

    func openExtensionSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.fskit.fsmodule")!)
    }
}
