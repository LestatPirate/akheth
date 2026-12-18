// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import Foundation

enum DiskFormat: String, CaseIterable, Identifiable {
    case ntfs = "NTFS", exfat = "exFAT", fat32 = "FAT32", apfs = "APFS", hfs = "Mac OS Expandido"
    var id: String { rawValue }

    /// O diskutil não cria NTFS: apaga-se com exFAT (a partição fica do tipo «dados Microsoft») e o mkntfs formata-a por cima.
    var personality: String {
        switch self { case .ntfs, .exfat: "ExFAT"; case .fat32: "MS-DOS FAT32"; case .apfs: "APFS"; case .hfs: "JHFS+" }
    }
    var scheme: String { self == .apfs || self == .hfs ? "GPT" : "MBR" }
    var note: String {
        switch self {
        case .ntfs: "Para usar no Windows e no Mac com o Akheth. Ficheiros de qualquer tamanho."
        case .exfat: "Funciona no Windows e no Mac sem programas extra. Bom para pens."
        case .fat32: "Compatível com quase tudo (TV, carro, consolas), mas ficheiros até 4 GB."
        case .apfs: "Só para Mac (macOS 10.13 ou mais recente). O melhor para SSD."
        case .hfs: "Só para Mac, incluindo Macs antigos."
        }
    }
    func cleanName(_ s: String) -> String {
        var n = Volumes.safeName(s)
        switch self {
        case .fat32: n = String(n.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == " " || $0 == "_" || $0 == "-") }.prefix(11))
        case .ntfs: n = String(n.prefix(32))
        default: break
        }
        return n.trimmingCharacters(in: .whitespaces).isEmpty ? "SEM NOME" : n
    }
}

struct PhysicalDisk: Identifiable, Hashable {
    let id: String          // /dev/diskN
    let name: String
    let size: Int64
}

enum Formatter {
    /// Só discos externos físicos: o disco interno do Mac nunca aparece aqui.
    static func externalDisks() async -> [PhysicalDisk] {
        let r = await Shell.run("/usr/sbin/diskutil", ["list", "-plist", "external", "physical"])
        guard let plist = try? PropertyListSerialization.propertyList(from: Data(r.output.utf8), format: nil) as? [String: Any],
              let whole = plist["WholeDisks"] as? [String] else { return [] }
        var out: [PhysicalDisk] = []
        for d in whole { if let p = await info(d) { out.append(p) } }
        return out
    }

    static func info(_ d: String) async -> PhysicalDisk? {
        let r = await Shell.run("/usr/sbin/diskutil", ["info", "-plist", d])
        guard let i = try? PropertyListSerialization.propertyList(from: Data(r.output.utf8), format: nil) as? [String: Any],
              i["Internal"] as? Bool != true, i["WholeDisk"] as? Bool == true else { return nil }
        let name = (i["MediaName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Disco externo"
        return PhysicalDisk(id: "/dev/" + d.replacingOccurrences(of: "/dev/", with: ""), name: name, size: (i["Size"] as? NSNumber)?.int64Value ?? 0)
    }

    /// Apaga o disco inteiro e cria uma partição com o formato pedido.
    static func format(_ disk: PhysicalDisk, name: String, as fmt: DiskFormat, step: @escaping @MainActor (String) -> Void) async throws {
        let label = fmt.cleanName(name)
        await step("A desmontar…")
        try await AppDelegate.volumes.unmountAll(of: disk.id)
        let um = await Shell.run("/usr/sbin/diskutil", ["unmountDisk", disk.id])
        guard um.status == 0 else { throw ShellError(message: "O disco está a ser usado. Fecha os ficheiros abertos e tenta outra vez.") }

        await step("A apagar o disco…")
        let args = ["eraseDisk", fmt.personality, fmt == .ntfs ? "AKHETH" : label, fmt.scheme, disk.id]
        var e = await Shell.run("/usr/sbin/diskutil", args)
        if e.status != 0 {
            _ = try await Shell.admin("diskutil \"$@\"", args)
            e = (0, "")
        }
        guard fmt == .ntfs else { return }

        await step("A criar o NTFS…")
        let part = disk.id + "s1"
        _ = await Shell.run("/usr/sbin/diskutil", ["unmount", part])
        let i = await Shell.run("/usr/sbin/diskutil", ["info", "-plist", part])
        guard let info = try? PropertyListSerialization.propertyList(from: Data(i.output.utf8), format: nil) as? [String: Any],
              let offset = (info["PartitionMapPartitionOffset"] as? NSNumber)?.int64Value else {
            throw ShellError(message: "Não encontrei a partição nova.")
        }
        // Um disco que já é do utilizador abre-se diretamente; senão, pelo authopen (o macOS pede a senha para formatar).
        let direct = open(part, O_RDWR)
        let fd = direct >= 0 ? direct : try await Shell.authopen(part)
        defer { close(fd) }
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("akheth-\(UUID().uuidString).log").path
        defer { try? FileManager.default.removeItem(atPath: log) }
        let r = await Shell.run(Dependencies.tool("mkntfs"), ["-Q", "-L", label, "-p", String(offset / 512), "-H", "255", "-S", "63", "/dev/fd/3"], fd3: fd, log: log)
        guard r == 0 else {
            let t = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
            throw ShellError(message: "O mkntfs falhou: " + (t.split(whereSeparator: \.isNewline).last.map(String.init) ?? "código \(r)"))
        }
        await step("A montar…")
        // Pede ao macOS que volte a ler a partição: passa a ser NTFS e o Akheth monta-a em escrita.
        _ = await Shell.run("/usr/sbin/diskutil", ["mount", part])
    }
}
