// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import Foundation

struct ShellError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum Shell {
    /// Corre um programa sem passar por uma shell. stdout e stderr vêm juntos.
    static func run(_ path: String, _ args: [String]) async -> (status: Int32, output: String) {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
                p.standardOutput = pipe
                p.standardError = pipe
                do { try p.run() } catch { return done.resume(returning: (-1, error.localizedDescription)) }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                done.resume(returning: (p.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
        }
    }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Corre um guião como root, com o pedido de senha do macOS. O guião segue como argumento, nunca dentro do AppleScript,
    /// e os valores externos têm de vir em `args` (ficam em $1, $2, …).
    static func admin(_ script: String, _ args: [String] = []) async throws -> String {
        let full = "export PATH=/usr/bin:/bin:/usr/sbin:/sbin\nset -- " + args.map(quote).joined(separator: " ") + "\n" + script
        let r = await run("/usr/bin/osascript", ["-e", "on run argv", "-e",
            "do shell script (item 1 of argv) with administrator privileges", "-e", "end run", full])
        guard r.status == 0 else {
            if r.output.contains("-128") { throw ShellError(message: "Operação cancelada.") }
            let text = r.output.replacingOccurrences(of: "\r", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                .replacing(#/^\d+:\d+: execution error: /#, with: "").replacing(#/ \(-?\d+\)$/#, with: "")
            throw ShellError(message: text.isEmpty ? "O comando falhou." : text)
        }
        return r.output
    }
}

extension Shell {
    /// Abre um dispositivo com o `authopen` da Apple e devolve o descritor (leitura e escrita).
    /// Com a autorização do ajudante não aparece nenhum diálogo; sem ela, o macOS pede a senha.
    static func authopen(_ dev: String) async throws -> Int32 {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                var sv: [Int32] = [-1, -1]
                guard socketpair(AF_UNIX, SOCK_STREAM, 0, &sv) == 0 else { return done.resume(throwing: ShellError(message: "Não foi possível abrir o disco.")) }
                let err = FileManager.default.temporaryDirectory.appendingPathComponent("akheth-\(UUID().uuidString).err").path
                defer { close(sv[0]); try? FileManager.default.removeItem(atPath: err) }
                let st = spawnNow("/usr/libexec/authopen", ["-stdoutpipe", "-o", String(O_RDWR), dev], stdout: sv[1], log: err, wait: false)
                close(sv[1])
                var byte: UInt8 = 0
                var control = [UInt8](repeating: 0, count: 64)
                var fd: Int32 = -1
                withUnsafeMutablePointer(to: &byte) { b in
                    control.withUnsafeMutableBytes { c in
                        var iov = iovec(iov_base: UnsafeMutableRawPointer(b), iov_len: 1)
                        withUnsafeMutablePointer(to: &iov) { iovp in
                            var msg = msghdr(msg_name: nil, msg_namelen: 0, msg_iov: iovp, msg_iovlen: 1,
                                             msg_control: c.baseAddress, msg_controllen: socklen_t(c.count), msg_flags: 0)
                            if recvmsg(sv[0], &msg, 0) > 0, msg.msg_controllen >= 16 {
                                let h = c.load(as: cmsghdr.self)
                                if h.cmsg_level == SOL_SOCKET, h.cmsg_type == SCM_RIGHTS { fd = c.load(fromByteOffset: 12, as: Int32.self) }
                            }
                        }
                    }
                }
                if st.pid > 0 { var s: Int32 = 0; waitpid(st.pid, &s, 0) }
                if fd >= 0 { return done.resume(returning: fd) }
                let text = (try? String(contentsOfFile: err, encoding: .utf8)) ?? ""
                done.resume(throwing: ShellError(message: text.contains("not permitted") ? "BLOCKED" : text.isEmpty ? "Operação cancelada." : text))
            }
        }
    }

    /// Corre um programa com `fd` disponível como descritor 3 (/dev/fd/3). Saída para `log`. Devolve o código de saída.
    static func run(_ path: String, _ args: [String], fd3: Int32, log: String) async -> Int32 {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: spawnNow(path, args, fd3: fd3, log: log, wait: true).status) }
        }
    }

    private static func spawnNow(_ path: String, _ args: [String], stdout: Int32 = -1, fd3: Int32 = -1, log: String, wait: Bool) -> (pid: pid_t, status: Int32) {
        var fa: posix_spawn_file_actions_t?
        var attr: posix_spawnattr_t?
        posix_spawn_file_actions_init(&fa); posix_spawnattr_init(&attr)
        defer { posix_spawn_file_actions_destroy(&fa); posix_spawnattr_destroy(&attr) }
        // Os descritores sobem acima de 10 para que os dup2 seguintes não se atropelem.
        let out = stdout >= 0 ? fcntl(stdout, F_DUPFD_CLOEXEC, 10) : -1
        let three = fd3 >= 0 ? fcntl(fd3, F_DUPFD_CLOEXEC, 10) : -1
        defer { if out >= 0 { close(out) }; if three >= 0 { close(three) } }
        posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&fa, 2, log, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        if out >= 0 { posix_spawn_file_actions_adddup2(&fa, out, 1) } else { posix_spawn_file_actions_adddup2(&fa, 2, 1) }
        if three >= 0 { posix_spawn_file_actions_adddup2(&fa, three, 3) }
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
        let argv = ([path] + args).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawn(&pid, path, &fa, &attr, argv, environ) == 0 else { return (-1, -1) }
        guard wait else { return (pid, 0) }
        var s: Int32 = 0
        waitpid(pid, &s, 0)
        return (pid, (s & 0x7f) == 0 ? (s >> 8) & 0xff : -1)
    }
}

/// Compara versões numéricas: "5.10.0" > "5.9".
struct Version: Comparable, CustomStringConvertible {
    let parts: [Int]
    init(_ s: String) { parts = s.split { !$0.isNumber }.compactMap { Int($0) } }
    var description: String { parts.map(String.init).joined(separator: ".") }
    private func at(_ i: Int) -> Int { i < parts.count ? parts[i] : 0 }
    static func < (a: Version, b: Version) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) where a.at(i) != b.at(i) { return a.at(i) < b.at(i) }
        return false
    }
    static func == (a: Version, b: Version) -> Bool { !(a < b) && !(b < a) }
}

/// Registo em ficheiro: o registo do sistema esconde o texto das apps («<private>»).
/// App: ~/Library/Logs/Akheth.log; ajudante (root): /Library/Logs/Akheth-helper.log. Guarda até 1 MB e a versão anterior.
enum Log {
    private static let queue = DispatchQueue(label: "akheth.log")
    static let path = getuid() == 0 ? "/Library/Logs/Akheth-helper.log" : NSHomeDirectory() + "/Library/Logs/Akheth.log"
    static func note(_ text: String) {
        let line = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withInternetDateTime]) + " " + text + "\n"
        queue.sync {
            let fm = FileManager.default
            if let size = (try? fm.attributesOfItem(atPath: path))?[.size] as? NSNumber, size.intValue > 1_000_000 {
                try? fm.removeItem(atPath: path + ".old"); try? fm.moveItem(atPath: path, toPath: path + ".old")
            }
            if !fm.fileExists(atPath: path) { fm.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o644]) }
            guard let h = FileHandle(forWritingAtPath: path) else { return }
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        }
    }
}
