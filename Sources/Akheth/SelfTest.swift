// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import SwiftUI

/// `Akheth --selftest`: só leitura, não instala nem monta nada. Com `--download`, descarrega e confirma o macFUSE e apaga-o.
@MainActor enum SelfTest {
    static func run() async {
        var bad = 0
        func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FALHA", name); if !ok { bad += 1 } }
        check("versões", Version("5.10.0") > Version("5.9") && Version("macfuse-5.5.0") == Version("5.5") && Version("5.3.3") < Dependencies.minFuse)
        check("nomes hostis", Volumes.safeName("a,allow_root/../x") == "a allow_root .. x" && Volumes.safeName("..") == "NTFS" && Volumes.safeName("Disco Ção") == "Disco Ção")
        let evil = "a'; echo INJ; '$(echo INJ)"
        check("aspas", await Shell.run("/bin/sh", ["-c", "printf %s " + Shell.quote(evil)]).output == evil)
        let d = Dependencies()
        await d.checkAll()
        check("motor", d.engine == .ok)
        check("macFUSE no GitHub, com SHA-256", d.fuseLatest?.assets.contains { $0.name.hasSuffix(".dmg") && $0.digest != nil } == true)
        print("     macFUSE instalado:", d.fuseInstalled?.description ?? "não", "| último:", d.fuseLatest?.version.description ?? "?", "| estado:", d.fuse, "| extensão:", d.ext, "| rival:", d.rival ?? "-")
        if let i = CommandLine.arguments.firstIndex(of: "--engines"), i + 1 < CommandLine.arguments.count {
            print("     motores com", CommandLine.arguments[i + 1], "aberto:", Volumes.engines(holding: CommandLine.arguments[i + 1]))
            for e in Volumes.engines() { print("     motor", e.pid, e.files.filter { $0.hasPrefix("/dev/") }.map { "\($0) existe=\(access($0, F_OK) == 0)" }) }
        }
        if CommandLine.arguments.contains("--mount") {
            let t = await Dependencies.trialMount()
            if case .ok = t { check("montagem de teste", true) } else { check("montagem de teste: \(t)", false) }
        }
        if CommandLine.arguments.contains("--download"), let a = d.fuseLatest?.assets.first(where: { $0.name.hasSuffix(".dmg") }) {
            do { let r = try await Downloader.fetch(a) { _ in }; check("descarga confirmada", true)
                defer { try? FileManager.default.removeItem(at: r.file) }
                let pkg = try await Dependencies.extractPackage(r.file)
                check("pacote com a assinatura certa", true); try? FileManager.default.removeItem(at: pkg.deletingLastPathComponent()) }
            catch { check("descarga: \(error.localizedDescription)", false) }
        }
        exit(bad == 0 ? 0 : 1)
    }
}

/// `Akheth --disk mount|eject /dev/diskXsY`: o mesmo caminho dos botões da barra de menus, para testes com discos de teste.
@MainActor enum DiskCommand {
    static func run(_ action: String, _ dev: String) async {
        let v = AppDelegate.volumes
        v.start()
        try? await Task.sleep(for: .seconds(1))
        await v.adoptRunning()
        guard let vol = v.list.first(where: { $0.id == dev }) else { print("disco NTFS externo não encontrado:", dev); exit(2) }
        switch action { case "mount": await v.mountDisk(vol); case "repair": await v.repair(vol); default: await v.eject(vol) }
        try? await Task.sleep(for: .seconds(1))
        v.refresh()
        let now = v.list.first { $0.id == dev }
        print("erro:", v.error ?? "-", "| aviso:", v.notice ?? "-", "| montado em:", now?.mountPoint ?? "-", "| escrita:", now?.writable ?? false, "| macFUSE:", now?.ours ?? false)
        exit(v.error == nil ? 0 : 1)
    }
}

/// `Akheth --snapshots pasta`: imagens do assistente em cada estado.
@MainActor enum Snapshots {
    static func write(to dir: String) {
        _ = NSApplication.shared
        func shot(_ name: String, _ set: (Dependencies) -> Void) {
            let d = Dependencies(); d.engine = .ok; set(d)
            let r = ImageRenderer(content: SetupView(deps: d)); r.scale = 2
            guard let c = r.cgImage, let png = NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:]) else { return }
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
        shot("1-instalar") { $0.helper = .todo; $0.fuse = .todo; $0.ext = .waiting }
        shot("2-descarregar") { $0.helper = .todo; $0.fuse = .working("A descarregar… 62 %", 0.62); $0.ext = .waiting }
        shot("3-autorizar") { $0.helper = .todo; $0.fuse = .ok; $0.fuseInstalled = Version("5.5.0"); $0.ext = .todo }
        shot("3b-reiniciar") { $0.helper = .todo; $0.fuse = .ok; $0.fuseInstalled = Version("5.5.0"); $0.ext = .todo; $0.needsRestart = true }
        shot("3c-preparacao") { $0.fuse = .ok; $0.fuseInstalled = Version("5.5.0"); $0.ext = .ok; $0.helper = .todo }
        shot("4-pronto") { $0.fuse = .ok; $0.fuseInstalled = Version("5.5.0"); $0.ext = .ok; $0.helper = .ok }
    }
}
