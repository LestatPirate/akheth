// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import AppKit
import DiskArbitration
import UniformTypeIdentifiers

struct Volume: Identifiable, Equatable {
    let id: String          // /dev/diskXsY ou caminho da imagem
    var name: String
    var size: Int64
    var mountPoint: String?
    var writable = false
    var ours = false
    var isImage = false
}

@MainActor final class Volumes: ObservableObject {
    @Published var list: [Volume] = []
    @Published var busy: Set<String> = []
    @Published var error: String?
    @Published var notice: String?
    private var session: DASession?
    private var pending = false

    func start() {
        guard session == nil, let s = DASessionCreate(nil) else { return }
        session = s
        let me = Unmanaged.passUnretained(self).toOpaque()
        let changed: DADiskAppearedCallback = { _, ctx in
            let v = Unmanaged<Volumes>.fromOpaque(ctx!).takeUnretainedValue()
            DispatchQueue.main.async { v.scheduleRefresh() }
        }
        DARegisterDiskAppearedCallback(s, nil, changed, me)
        let gone: DADiskDisappearedCallback = { _, ctx in
            let v = Unmanaged<Volumes>.fromOpaque(ctx!).takeUnretainedValue()
            DispatchQueue.main.async { v.scheduleRefresh(); Task { @MainActor in await v.dropOrphans() } }
        }
        DARegisterDiskDisappearedCallback(s, nil, gone, me)
        // Enquanto o Akheth corre, o macOS não monta os discos NTFS só em leitura: monta-os o Akheth, em escrita.
        let approve: DADiskMountApprovalCallback = { disk, ctx in
            let v = Unmanaged<Volumes>.fromOpaque(ctx!).takeUnretainedValue()
            return MainActor.assumeIsolated { v.approve(disk) }
        }
        DARegisterDiskMountApprovalCallback(s, nil, approve, me)
        DASessionSetDispatchQueue(s, .main)
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.scheduleRefresh() }
            }
        }
        refresh()
    }

    private func scheduleRefresh() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.pending = false; self.refresh() }
    }

    private struct Mount { let from: String, on: String, type: String, readOnly: Bool }
    private func mounts() -> [Mount] {
        var p: UnsafeMutablePointer<statfs>?
        let n = getmntinfo_r_np(&p, MNT_NOWAIT)
        guard n > 0, let p else { return [] }
        defer { free(p) }
        func str<T>(_ t: T) -> String { withUnsafeBytes(of: t) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
        return (0..<Int(n)).map { Mount(from: str(p[$0].f_mntfromname), on: str(p[$0].f_mntonname), type: str(p[$0].f_fstypename),
                                        readOnly: p[$0].f_flags & UInt32(MNT_RDONLY) != 0) }
    }

    func refresh() {
        guard let session else { return }
        let table = mounts()
        func apply(_ v: inout Volume) {
            let m = ours[v.id].flatMap { mp in table.first { $0.on == mp && $0.type.contains("fuse") } } ?? table.first { $0.from == v.id }
            v.mountPoint = m?.on
            v.writable = m.map { !$0.readOnly } ?? false
            v.ours = m?.type.contains("fuse") ?? false
        }
        var out: [Volume] = []
        let names = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        for n in names where n.wholeMatch(of: #/disk\d+(s\d+)?/#) != nil {
            guard let d = DADiskCreateFromBSDName(nil, session, n), let i = DADiskCopyDescription(d) as? [CFString: Any],
                  (i[kDADiskDescriptionVolumeKindKey] as? String)?.lowercased().contains("ntfs") == true,
                  i[kDADiskDescriptionDeviceInternalKey] as? Bool != true else { continue }
            var v = Volume(id: "/dev/" + n, name: i[kDADiskDescriptionVolumeNameKey] as? String ?? "NTFS",
                           size: (i[kDADiskDescriptionMediaSizeKey] as? NSNumber)?.int64Value ?? 0)
            apply(&v); out.append(v)
        }
        for var v in list where v.isImage { apply(&v); if v.mountPoint != nil || busy.contains(v.id) { out.append(v) } }
        list = out.sorted { $0.id < $1.id }
        if let e = errorID, !out.contains(where: { $0.id == e }), !busy.contains(e) { error = nil; errorID = nil }
        autoPrepare(out)
    }

    /// O nome vem do disco, logo não é de confiança: sem barras, vírgulas (separam opções) nem caracteres de controlo.
    nonisolated static func safeName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\,:").union(.controlCharacters)
        let c = String(s.components(separatedBy: bad).joined(separator: " ").prefix(60)).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        return c.isEmpty ? "NTFS" : c
    }
    /// Escolhe um ponto de montagem livre sem tocar em volumes montados (isso faria o macOS pedir acesso a volumes amovíveis):
    /// primeiro a tabela de montagens; só se olha para o disco quando o caminho não é um volume montado.
    private func freeMountPoint(_ name: String) -> String {
        let base = "/Volumes/" + Self.safeName(name)
        let busy = Set(mounts().map(\.on))
        func free(_ p: String) -> Bool {
            guard !busy.contains(p) else { return false }
            // Uma pasta vazia, nossa e sem nada montado é o que fica de uma montagem interrompida (disco arrancado).
            // Não se pode apagar (/Volumes é do root), mas pode-se montar nela; ao desmontar, o macFUSE apaga-a.
            var st = stat()
            if lstat(p, &st) == 0, st.st_mode & S_IFMT == S_IFDIR, st.st_uid == getuid(),
               (try? FileManager.default.contentsOfDirectory(atPath: p))?.isEmpty == true {
                Log.note("pasta vazia \(p) reaproveitada")
                return true
            }
            return !FileManager.default.fileExists(atPath: p)
        }
        if free(base) { return base }
        return (1...99).map { "\(base) \($0)" }.first(where: free) ?? base + " " + UUID().uuidString
    }
    private func options(_ mp: String) -> String {
        "backend=fskit,local,norecover,hide_hid_files,user_xattr,uid=\(getuid()),gid=\(getgid()),umask=022,volname=" + (mp as NSString).lastPathComponent
    }

    nonisolated static func explain(probe code: Int32, _ output: String = "") -> String {
        // O ntfs-3g dá o código da hibernação a qualquer «Operation not permitted».
        if output.contains("Operation not permitted") { return blocked }
        switch code {
        case 12: return "Este volume não é NTFS."
        case 13: return "O NTFS tem erros. Usa «Verificar e reparar» no menu do disco; se continuar, liga-o ao Windows e corre «chkdsk /f»."
        case 14: return "O Windows está em hibernação neste disco. No Windows, desliga o Arranque rápido e encerra por completo."
        case 15: return "O disco não foi ejetado em segurança. Usa «Verificar e reparar» no menu do disco para o voltar a pôr em escrita."
        default: return "Não foi possível verificar o volume (código \(code))."
        }
    }

    /// O disco desapareceu a meio (retirado, ou um hub USB que se desligou): não é um erro a mostrar.
    private struct Vanished: Error {}
    /// Disco a que se refere o erro mostrado: se o disco sair, o erro deixa de fazer sentido e desaparece.
    private var errorID: String?

    private func perform(_ id: String, _ work: () async throws -> Void) async {
        guard !busy.contains(id) else { return }
        busy.insert(id); error = nil; errorID = nil
        do { try await work() }
        catch is Vanished { Log.note("\(id) desapareceu antes de ficar pronto (desligado ou hub reiniciado); nada a fazer") }
        catch { self.error = error.localizedDescription; errorID = id; Log.note("\(id): \(error.localizedDescription)") }
        busy.remove(id)
        refresh()
    }

    func mountImage(_ url: URL) async {
        let path = url.path
        await perform(path) {
            let probe = await Shell.run(Dependencies.tool("ntfs-3g.probe"), ["--readwrite", path])
            guard probe.status == 0 else { throw ShellError(message: Self.explain(probe: probe.status, probe.output)) }
            let mp = freeMountPoint(url.deletingPathExtension().lastPathComponent)
            if !list.contains(where: { $0.id == path }) {
                let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
                list.append(Volume(id: path, name: (mp as NSString).lastPathComponent, size: size, isImage: true))
            }
            try await launch(image: path, at: mp)
        }
    }

    private func launch(image: String, at mp: String) async throws {
        // O ntfs-3g fica em segundo plano e herdaria o pipe: a saída vai para um ficheiro.
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("akheth-\(UUID().uuidString).log").path
        defer { try? FileManager.default.removeItem(atPath: log) }
        let r = await Shell.run("/bin/sh", ["-c", "exec \"$1\" \"$2\" \"$3\" -o \"$4\" >\"$5\" 2>&1 </dev/null", "sh",
                                            Dependencies.tool("ntfs-3g"), image, mp, options(mp), log])
        guard r.status == 0 else { throw ShellError(message: Self.friendly((try? String(contentsOfFile: log, encoding: .utf8)) ?? "")) }
    }

    nonisolated static func friendly(_ log: String) -> String {
        if log.contains("extension not enabled") || log.contains("extension not found") {
            Task { @MainActor in Dependencies.forgetExtension(); await AppDelegate.deps.checkExtension() }
            return "A extensão do macFUSE está desligada. Abre o assistente para a ativar." }
        return "Não foi possível montar. " + (log.split(separator: "\n").last.map(String.init) ?? "")
    }

    nonisolated static let blocked = "O macOS não deixou abrir este disco. O disco não foi alterado e continua disponível só para leitura."

    /// Pontos de montagem do Akheth por dispositivo: as montagens do FSKit aparecem com outro nome de dispositivo.
    private var ours: [String: String] = [:]

    private enum Holder { case none, mounted(String), opening }

    /// Vê se algum ntfs-3g (desta ou de outra execução do Akheth) já tem o dispositivo aberto. O bloqueio do próprio
    /// ntfs-3g não impede duas montagens do mesmo dispositivo, e duas escritas em simultâneo podem corrompê-lo.
    private func holder(of dev: String) async -> Holder {
        for pid in Self.engines(holding: dev) {
            // Formato fixo do Akheth: «…/ntfs-3g /dev/fd/3 <ponto de montagem> -o backend=…»
            if let mp = await mountPoint(ofEngine: pid), mounts().contains(where: { $0.on == mp && $0.type.contains("fuse") }) { return .mounted(mp) }
            return .opening
        }
        return .none
    }

    /// Motores ntfs-3g do Akheth que têm o dispositivo aberto. Pergunta ao núcleo (libproc) em vez de usar o lsof,
    /// que consulta todos os volumes montados e faz o macOS pedir acesso a volumes amovíveis.
    nonisolated static func engines(holding dev: String) -> [pid_t] {
        let raw = dev.replacingOccurrences(of: "/dev/disk", with: "/dev/rdisk")
        return engines().filter { $0.files.contains(dev) || $0.files.contains(raw) }.map(\.pid)
    }

    /// Todos os motores ntfs-3g do Akheth, com os ficheiros que têm abertos.
    nonisolated static func engines() -> [(pid: pid_t, files: [String])] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var out: [(pid: pid_t, files: [String])] = []
        for pid in pids.prefix(max(0, n)) where pid > 0 {
            var path = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0,
                  String(cString: path).hasSuffix("/engine/ntfs-3g") else { continue }
            let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard size > 0 else { continue }
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.stride)
            let got = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, size)) / MemoryLayout<proc_fdinfo>.stride
            var files: [String] = []
            for f in fds.prefix(got) where f.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
                var vi = vnode_fdinfowithpath()
                guard proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDVNODEPATHINFO, &vi, Int32(MemoryLayout<vnode_fdinfowithpath>.size)) > 0 else { continue }
                files.append(withUnsafeBytes(of: vi.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) })
            }
            out.append((pid, files))
        }
        return out
    }

    /// Ponto de montagem de um motor do Akheth, lido dos seus argumentos.
    private func mountPoint(ofEngine pid: pid_t) async -> String? {
        let args = await Shell.run("/bin/ps", ["-ww", "-o", "args=", "-p", String(pid)]).output
        guard let a = args.range(of: " /dev/fd/3 "), let b = args.range(of: " -o backend=", range: a.upperBound..<args.endIndex) else { return nil }
        return String(args[a.upperBound..<b.lowerBound])
    }

    /// O disco foi retirado? O nó em /dev pode continuar a existir enquanto um motor o tiver aberto;
    /// o DiskArbitration já não lhe dá nome nem descrição.
    private func gone(_ dev: String) -> Bool {
        guard access(dev, F_OK) == 0 else { return true }
        guard let session else { return false }
        let name = (dev as NSString).lastPathComponent.replacingOccurrences(of: "rdisk", with: "disk")
        guard let d = DADiskCreateFromBSDName(nil, session, name), let i = DADiskCopyDescription(d) as? [CFString: Any] else { return true }
        return (i[kDADiskDescriptionMediaBSDNameKey] as? String) == nil
    }

    /// Discos retirados sem ejetar: o motor fica vivo e deixa uma montagem fantasma onde o que se grava se perde.
    /// Desmonta-a e termina o motor. Só toca em motores cujo disco já não existe.
    /// Um disco retirado gera vários avisos (disco e partições): uma limpeza de cada vez, repetida se chegar outro aviso.
    private var cleaning = false, cleanAgain = false
    func dropOrphans() async {
        if cleaning { cleanAgain = true; return }
        cleaning = true
        defer { cleaning = false }
        repeat { cleanAgain = false; await dropOrphansOnce() } while cleanAgain
    }

    private func dropOrphansOnce() async {
        let all = Self.engines()
        Log.note("à procura de montagens fantasma (\(all.count) motores)")
        for e in all {
            let devs = e.files.filter { $0.hasPrefix("/dev/disk") || $0.hasPrefix("/dev/rdisk") }
            guard !devs.isEmpty, devs.allSatisfy(gone) else { continue }
            let mp = await mountPoint(ofEngine: e.pid)
            Log.note("motor órfão \(e.pid) de \(devs.joined(separator: ",")) em \(mp ?? "?")")
            if let mp, mounts().contains(where: { $0.on == mp && $0.type.contains("fuse") }) {
                let r = await Shell.run("/sbin/umount", [mp])
                if r.status != 0 { Log.note("umount \(mp): \(r.output)"); _ = await Shell.run("/sbin/umount", ["-f", mp]) }
            }
            for _ in 0..<10 where kill(e.pid, 0) == 0 { try? await Task.sleep(for: .milliseconds(300)) }
            if kill(e.pid, 0) == 0 { kill(e.pid, SIGTERM) }
            Log.note("montagem fantasma de \(devs.joined(separator: ",")) removida (motor \(e.pid))")
        }
        for (id, _) in ours where gone(id) { ours[id] = nil }
        refresh()
    }

    /// Ao abrir a app: reconhece os discos que já estão montados pelo Akheth.
    func adoptRunning() async {
        await dropOrphans()
        for v in list where !v.isImage && ours[v.id] == nil {
            if case .mounted(let mp) = await holder(of: v.id) { ours[v.id] = mp }
        }
        refresh()
    }

    /// Desmonta a montagem só de leitura do macOS, abre o disco pelo `authopen` e monta-o com o ntfs-3g.
    /// Se algo falhar, devolve o disco ao macOS em só leitura.
    func mountDisk(_ v: Volume) async {
        await perform(v.id) {
            switch await holder(of: v.id) {
            case .mounted(let mp): ours[v.id] = mp; return
            case .opening: throw ShellError(message: "«\(v.name)» ainda está a ser montado.")
            case .none: break
            }
            if v.mountPoint != nil {
                guard await Shell.run("/usr/sbin/diskutil", ["unmount", v.id]).status == 0 else {
                    throw ShellError(message: "«\(v.name)» está a ser usado. Fecha os ficheiros abertos e tenta outra vez.")
                }
            }
            // O ajudante cria a autorização quando o disco aparece; a app pode chegar primeiro. Sem ela, o macOS pediria a senha.
            if Helper.installed {
                var ok = false
                for _ in 0..<40 {
                    if await Helper.ready(v.id) { ok = true; break }
                    if gone(v.id) { throw Vanished() }
                    try? await Task.sleep(for: .milliseconds(250))
                }
                if !ok { Log.note("sem autorização para \(v.id) ao fim de 10 s") }
            }
            if gone(v.id) { throw Vanished() }
            let fd: Int32
            do { fd = try await Shell.authopen(v.id) } catch {
                if gone(v.id) { throw Vanished() }
                await giveBack(v.id)
                throw error.localizedDescription == "BLOCKED" ? ShellError(message: Self.blocked) : error
            }
            defer { close(fd) }
            let log = FileManager.default.temporaryDirectory.appendingPathComponent("akheth-\(UUID().uuidString).log").path
            defer { try? FileManager.default.removeItem(atPath: log) }
            let probe = await Shell.run(Dependencies.tool("ntfs-3g.probe"), ["--readwrite", "/dev/fd/3"], fd3: fd, log: log)
            guard probe == 0 else {
                let out = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
                await giveBack(v.id)
                throw ShellError(message: Self.explain(probe: probe, out))
            }
            // Nunca montar em escrita um disco que outro sistema de ficheiros tenha montado entretanto.
            guard !mounts().contains(where: { $0.from == v.id }), ours[v.id] == nil, case .none = await holder(of: v.id) else {
                throw ShellError(message: "«\(v.name)» voltou a ser montado por outro programa. Tenta outra vez.")
            }
            let mp = freeMountPoint(v.name)
            let r = await Shell.run(Dependencies.tool("ntfs-3g"), ["/dev/fd/3", mp, "-o", options(mp)], fd3: fd, log: log)
            guard r == 0 else {
                await giveBack(v.id)
                throw ShellError(message: Self.friendly((try? String(contentsOfFile: log, encoding: .utf8)) ?? ""))
            }
            ours[v.id] = mp; Log.note("\(v.id) montado em escrita em \(mp)")
            try await appear(mp, of: v.id)
        }
    }

    /// O FSKit demora uns segundos a mostrar a montagem depois de o ntfs-3g ir para segundo plano.
    /// Pode demorar mais, por exemplo na primeira montagem depois de atualizar o macOS (o macFUSE volta a registar a extensão).
    /// Enquanto o motor estiver vivo e com o disco aberto, espera-se; a montagem acaba por aparecer.
    private func appear(_ mp: String, of dev: String) async throws {
        for i in 0..<180 {
            if mounts().contains(where: { $0.on == mp && $0.type.contains("fuse") }) { return }
            if gone(dev) { throw Vanished() }
            if i % 10 == 9, Self.engines(holding: dev).isEmpty {
                throw ShellError(message: "O motor NTFS parou antes de montar «\((mp as NSString).lastPathComponent)». Desliga o disco e volta a ligá-lo.")
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        Log.note("\(dev): a montagem ainda não apareceu ao fim de 90 s; o motor continua a trabalhar")
    }

    /// Só é seguro retirar ou apagar o disco depois de o motor fechar o dispositivo (acabou de gravar).
    private func released(_ dev: String) async -> Bool {
        for _ in 0..<60 {
            if case .none = await holder(of: dev) { return true }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return false
    }

    /// Discos que o macOS pode montar à sua maneira: depois de uma falha nossa, ou a pedido.
    private var allowApple: Set<String> = []

    private func approve(_ disk: DADisk) -> Unmanaged<DADissenter>? {
        guard autoMount, !stopped, AppDelegate.deps.ready, Helper.installed,
              let d = DADiskCopyDescription(disk) as? [CFString: Any], let bsd = Helper.eligible(d) else { return nil }
        let id = "/dev/" + bsd
        guard !allowApple.contains(id) else { return nil }
        // Imagens de disco: se a montagem for recusada, o hdiutil desliga a imagem. Aí o macOS monta primeiro e o autoPrepare troca depois.
        guard !((d[kDADiskDescriptionDeviceProtocolKey] as? String) ?? "").contains("Disk Image"),
              !((d[kDADiskDescriptionDeviceProtocolKey] as? String) ?? "").contains("Virtual") else { return nil }
        if !autoTried.contains(id) && !busy.contains(id) {
            autoTried.insert(id)
            let v = Volume(id: id, name: d[kDADiskDescriptionVolumeNameKey] as? String ?? "NTFS",
                           size: (d[kDADiskDescriptionMediaSizeKey] as? NSNumber)?.int64Value ?? 0)
            Task { await self.mountDisk(v) }
        }
        let why = DADissenterCreate(nil, DAReturn(kDAReturnNotPermitted), "O Akheth monta este disco em leitura e escrita." as CFString)
        return Unmanaged.passRetained(why)
    }

    /// Devolve o disco ao macOS, que o monta só em leitura.
    func giveBack(_ id: String) async {
        allowApple.insert(id)
        _ = await Shell.run("/usr/sbin/diskutil", ["mount", id])
    }

    /// Desmonta tudo o que o Akheth montou de um disco físico (por exemplo, antes de o formatar).
    func unmountAll(of disk: String) async throws {
        await adoptRunning()
        for (id, mp) in ours where id.hasPrefix(disk + "s") {
            guard await Shell.run("/sbin/umount", [mp]).status == 0, await released(id) else {
                throw ShellError(message: "O disco está a ser usado. Fecha os ficheiros abertos e tenta outra vez.")
            }
            ours[id] = nil
        }
        refresh()
    }

    /// Discos já tentados nesta ligação: não se insiste depois de um erro ou de a pessoa ejetar.
    private var autoTried: Set<String> = []
    /// Preparar para escrita ao ligar é o comportamento da app, sempre ligado.
    let autoMount = true

    private func autoPrepare(_ found: [Volume]) {
        autoTried.formIntersection(found.map(\.id))
        allowApple.formIntersection(found.map(\.id))
        for id in ours.keys where !found.contains(where: { $0.id == id && $0.ours }) && !busy.contains(id) { ours[id] = nil }
        guard autoMount, !stopped, AppDelegate.deps.ready, Helper.installed else { return }
        for v in found where !v.isImage && !v.ours && !autoTried.contains(v.id) && !busy.contains(v.id) {
            autoTried.insert(v.id)
            Task {
                try? await Task.sleep(for: .seconds(4))   // deixa o macOS acabar a sua montagem só de leitura
                if let now = list.first(where: { $0.id == v.id }) { await mountDisk(now) }
            }
        }
    }

    /// Ao desinstalar, o Akheth deixa de montar discos.
    private var stopped = false

    /// Desmonta tudo o que o Akheth montou e devolve cada disco ao macOS, só em leitura. Devolve o problema, se houver.
    func releaseAll() async -> String? {
        stopped = true
        await adoptRunning()
        for (id, mp) in ours {
            var ok = await Shell.run("/usr/sbin/diskutil", ["unmount", mp]).status == 0
            if !ok { ok = await Shell.run("/sbin/umount", [mp]).status == 0 }
            guard ok, await released(id) else {
                stopped = false
                return "«\((mp as NSString).lastPathComponent)» está a ser usado. Fecha os ficheiros abertos e tenta outra vez."
            }
            ours[id] = nil
            await giveBack(id)
        }
        refresh()
        return nil
    }

    /// Verifica e repara o NTFS com o ntfsfix: corrige a tabela de ficheiros ($MFT e a cópia $MFTMirr), limpa o registo
    /// de alterações de um disco retirado sem ejetar e marca o disco para o Windows o verificar a fundo (chkdsk) no próximo arranque.
    /// Desmonta o disco, repara-o e volta a montá-lo em escrita.
    func repair(_ v: Volume) async {
        notice = nil
        var fixed = false
        await perform(v.id) {
            autoTried.insert(v.id)
            if let mp = ours[v.id] ?? (v.ours ? v.mountPoint : nil) {
                var ok = await Shell.run("/usr/sbin/diskutil", ["unmount", mp]).status == 0
                if !ok { ok = await Shell.run("/sbin/umount", [mp]).status == 0 }
                guard ok, await released(v.id) else { throw ShellError(message: "«\(v.name)» está a ser usado. Fecha os ficheiros abertos e tenta outra vez.") }
                ours[v.id] = nil
            } else if v.mountPoint != nil {
                guard await Shell.run("/usr/sbin/diskutil", ["unmount", v.id]).status == 0 else {
                    throw ShellError(message: "«\(v.name)» está a ser usado. Fecha os ficheiros abertos e tenta outra vez.")
                }
            }
            if Helper.installed { for _ in 0..<40 { if await Helper.ready(v.id) { break }; try? await Task.sleep(for: .milliseconds(250)) } }
            let fd: Int32
            do { fd = try await Shell.authopen(v.id) } catch {
                await giveBack(v.id)
                throw error.localizedDescription == "BLOCKED" ? ShellError(message: Self.blocked) : error
            }
            defer { close(fd) }
            let log = FileManager.default.temporaryDirectory.appendingPathComponent("akheth-\(UUID().uuidString).log").path
            defer { try? FileManager.default.removeItem(atPath: log) }
            // O macOS pode voltar a montar o disco só em leitura entretanto (as imagens de disco, por exemplo): desmonta-se outra vez.
            var r: Int32 = -1, out = ""
            for attempt in 0..<3 {
                if mounts().contains(where: { $0.from == v.id }) { _ = await Shell.run("/usr/sbin/diskutil", ["unmount", v.id]) }
                r = await Shell.run(Dependencies.tool("ntfsfix"), ["/dev/fd/3"], fd3: fd, log: log)
                out = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
                if r == 0 || out.contains("hibernat") || attempt == 2 { break }
                try? await Task.sleep(for: .seconds(1))
            }
            Log.note("ntfsfix \(v.id): \(r) \(out.replacingOccurrences(of: "\n", with: " | "))")
            guard r == 0 else {
                await giveBack(v.id)
                if out.contains("hibernat") { throw ShellError(message: Self.explain(probe: 14)) }
                throw ShellError(message: "O Akheth não conseguiu reparar «\(v.name)». Liga-o ao Windows e corre «chkdsk /f».")
            }
            fixed = true
        }
        guard fixed else { return }
        if let now = list.first(where: { $0.id == v.id }) { await mountDisk(now) }
        if error == nil { notice = "«\(v.name)» foi verificado e reparado. Se o ligares a um Windows, ele vai verificá-lo a fundo uma vez." }
    }

    func eject(_ v: Volume) async {
        await perform(v.id) {
            if let mp = v.mountPoint {
                // O diskutil nem sempre consegue desmontar volumes do macFUSE; o umount consegue.
                var ok = await Shell.run("/usr/sbin/diskutil", ["unmount", mp]).status == 0
                if !ok { ok = await Shell.run("/sbin/umount", [mp]).status == 0 }
                guard ok else { throw ShellError(message: "Não foi possível desmontar «\(v.name)». Fecha os ficheiros abertos e tenta outra vez.") }
            }
            if !v.isImage {
                guard await released(v.id) else { throw ShellError(message: "«\(v.name)» ainda está a gravar. Não desligues o disco.") }
                autoTried.insert(v.id)
                let r = await Shell.run("/usr/sbin/diskutil", ["eject", v.id])
                guard r.status == 0 else { throw ShellError(message: "Não foi possível ejetar «\(v.name)». Não desligues o disco ainda.") }
            }
        }
    }

    func pickImage() {
        let p = NSOpenPanel()
        p.message = "Escolhe uma imagem NTFS (.img)"
        p.allowedContentTypes = [.diskImage, .data]
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let u = p.url { Task { await mountImage(u) } }
    }
}
