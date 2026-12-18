// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import DiskArbitration
import Foundation

/// Ajudante de sistema, instalado uma vez com a senha.
///
/// O macOS só deixa ferramentas da Apple abrirem discos externos diretamente; o Akheth usa o `authopen` da Apple, que
/// normalmente pede a senha. Quando aparece um disco NTFS externo, o ajudante cria uma autorização só para esse
/// dispositivo (/dev/diskX ou /dev/diskXsY, leitura e escrita, para utilizadores com sessão aberta, sem senha),
/// e apaga-a quando o disco desaparece.
/// Não toca em discos internos nem noutros sistemas de ficheiros, e não abre nenhum disco ele próprio.
enum Helper {
    static let label = "io.github.lestatpirate.akheth.helper"
    static let version = "4"
    static let path = "/Library/PrivilegedHelperTools/\(label)"
    static let plist = "/Library/LaunchDaemons/\(label).plist"
    static let record = "/var/db/\(label).rights"

    static var installed: Bool {
        FileManager.default.fileExists(atPath: plist)
            && (try? String(contentsOfFile: path + ".version", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == version
    }

    static var installedVersionDiffers: Bool { FileManager.default.fileExists(atPath: plist) && !installed }

    static func install() async throws {
        guard let exe = Bundle.main.executablePath else { throw ShellError(message: "Não encontrei o Akheth.") }
        _ = try await Shell.admin(installScript, [exe, version, label])
    }

    static let installScript = """
    set -e
    H=/Library/PrivilegedHelperTools/$3
    P=/Library/LaunchDaemons/$3.plist
    launchctl bootout system/$3 2>/dev/null || true
    mkdir -p /Library/PrivilegedHelperTools
    cp "$1" "$H.new"; chown root:wheel "$H.new"; chmod 755 "$H.new"; mv -f "$H.new" "$H"
    cat > "$P" <<PLIST
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
    <key>Label</key><string>$3</string>
    <key>ProgramArguments</key><array><string>$H</string><string>--helper</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    </dict></plist>
    PLIST
    chown root:wheel "$P"; chmod 644 "$P"
    printf '%s\\n' "$2" > "$H.version"; chmod 644 "$H.version"
    launchctl bootstrap system "$P"
    """

    /// Para o desinstalador: tira o ajudante e as autorizações que ele tenha deixado.
    static let uninstallScript = """
    launchctl bootout system/$1 2>/dev/null
    if [ -f "/var/db/$1.rights" ]; then while read -r r; do security authorizationdb remove "$r" >/dev/null 2>&1; done < "/var/db/$1.rights"; fi
    rm -f "/Library/LaunchDaemons/$1.plist" "/Library/PrivilegedHelperTools/$1" "/Library/PrivilegedHelperTools/$1.version" "/var/db/$1.rights"
    """

    static let rule = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
    <key>class</key><string>user</string><key>group</key><string>staff</string>
    <key>authenticate-user</key><false/><key>allow-root</key><false/><key>shared</key><false/>
    <key>comment</key><string>Akheth: temporary, this NTFS disk only, removed when it is disconnected.</string>
    </dict></plist>
    """

    /// Para a app: a autorização deste disco já existe? (Ler regras não precisa de senha.)
    static func ready(_ dev: String) async -> Bool {
        let bsd = dev.replacingOccurrences(of: "/dev/", with: "")
        return await Shell.run("/usr/bin/security", ["authorizationdb", "read", right(bsd)]).output.contains("Akheth: temporary")
    }

    static func right(_ bsd: String) -> String { "sys.openfile.readwrite./dev/\(bsd)" }
    private static var granted = Set<String>()

    // MARK: daemon (launchd, root)

    static func run() -> Never {
        // Autorizações que tenham ficado de uma execução anterior (por exemplo, um corte de energia).
        for r in ((try? String(contentsOfFile: record, encoding: .utf8)) ?? "").split(separator: "\n") { security(["remove", String(r)]) }
        save()
        guard let s = DASessionCreate(nil) else { exit(1) }
        DARegisterDiskAppearedCallback(s, nil, { disk, _ in Helper.appeared(disk) }, nil)
        DARegisterDiskDescriptionChangedCallback(s, nil, nil, { disk, _, _ in Helper.appeared(disk) }, nil)
        DARegisterDiskDisappearedCallback(s, nil, { disk, _ in Helper.disappeared(disk) }, nil)
        DASessionSetDispatchQueue(s, .main)
        dispatchMain()
    }

    static func eligible(_ d: [CFString: Any]) -> String? {
        guard let bsd = d[kDADiskDescriptionMediaBSDNameKey] as? String,
              bsd.wholeMatch(of: #/disk\d+(s\d+)?/#) != nil,
              (d[kDADiskDescriptionVolumeKindKey] as? String)?.lowercased().contains("ntfs") == true,
              d[kDADiskDescriptionDeviceInternalKey] as? Bool != true else { return nil }
        return bsd
    }

    private static func appeared(_ disk: DADisk) {
        guard let d = DADiskCopyDescription(disk) as? [CFString: Any], let bsd = eligible(d) else { return }
        let r = right(bsd)
        guard !granted.contains(r) else { return }
        if security(["write", r], input: rule) { granted.insert(r); save(); Log.note("\(bsd) pronto para o Akheth") }
        else { Log.note("não foi possível preparar \(bsd)") }
    }

    private static func disappeared(_ disk: DADisk) {
        guard let c = DADiskGetBSDName(disk) else { return }
        let r = right(String(cString: c))
        guard granted.contains(r) else { return }
        security(["remove", r]); granted.remove(r); save()
    }

    private static func save() {
        try? (granted.sorted().joined(separator: "\n") + "\n").write(toFile: record, atomically: true, encoding: .utf8)
    }

    /// Corre o `security` com posix_spawn e waitpid: o Process da Foundation pode ficar à espera para sempre num daemon
    /// que só tem dispatchMain(). Ao fim de 10 s, o processo é terminado.
    @discardableResult private static func security(_ args: [String], input: String? = nil) -> Bool {
        var inPath: String?
        if let input {
            let p = NSTemporaryDirectory() + "akheth-rule-\(UUID().uuidString).plist"
            guard (try? input.write(toFile: p, atomically: true, encoding: .utf8)) != nil else { return false }
            inPath = p
        }
        defer { if let inPath { unlink(inPath) } }
        var fa: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fa)
        defer { posix_spawn_file_actions_destroy(&fa) }
        posix_spawn_file_actions_addopen(&fa, 0, inPath ?? "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&fa, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0)
        let argv = (["/usr/bin/security", "authorizationdb"] + args).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawn(&pid, "/usr/bin/security", &fa, nil, argv, environ) == 0 else { return false }
        var status: Int32 = 0
        for _ in 0..<100 {
            let r = waitpid(pid, &status, WNOHANG)
            if r == pid { return (status & 0x7f) == 0 && (status >> 8) & 0xff == 0 }
            if r < 0 { return false }
            usleep(100_000)
        }
        kill(pid, SIGKILL); waitpid(pid, &status, 0)
        Log.note("o security não respondeu (\(args.joined(separator: " ")))")
        return false
    }
}
