// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import AppKit

/// Remove o Akheth do Mac: desmonta os discos (que voltam ao macOS só em leitura), tira o ajudante do sistema,
/// desliga o arranque com o Mac, apaga as preferências, a cache e o registo, e põe a app no Lixo.
/// O macFUSE fica: outras apps (por exemplo, o VeraCrypt) podem precisar dele.
@MainActor enum Uninstaller {
    static func confirmAndRun() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Desinstalar o Akheth NTFS?"
        a.informativeText = """
        Os discos NTFS ligados ficam só para leitura, o ajudante sai do sistema (o macOS pede a tua senha) \
        e o Akheth vai para o Lixo. Os teus discos e ficheiros não são alterados.

        O macFUSE fica instalado, porque outras apps podem usá-lo.
        """
        a.alertStyle = .warning
        a.addButton(withTitle: "Desinstalar").hasDestructiveAction = true
        a.addButton(withTitle: "Cancelar")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        Task { await run() }
    }

    static func run() async {
        let volumes = AppDelegate.volumes
        if let problem = await volumes.releaseAll() { return fail(problem) }
        if FileManager.default.fileExists(atPath: Helper.plist) || FileManager.default.fileExists(atPath: Helper.path) {
            do { _ = try await Shell.admin(Helper.uninstallScript, [Helper.label]) }
            catch { return fail(error.localizedDescription) }
        }
        LoginItem.set(false)
        let fm = FileManager.default
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        try? fm.removeItem(at: fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("io.github.lestatpirate.akheth"))
        try? fm.removeItem(at: AppIcon.customURL.deletingLastPathComponent())
        try? fm.removeItem(atPath: Log.path); try? fm.removeItem(atPath: Log.path + ".old")
        let trashed = (try? await NSWorkspace.shared.recycle([Bundle.main.bundleURL])) != nil

        let done = NSAlert()
        done.messageText = "O Akheth NTFS foi desinstalado"
        done.informativeText = trashed ? "Obrigado por o teres usado." : "Falta só arrastar o Akheth das Aplicações para o Lixo."
        done.runModal()
        NSApp.terminate(nil)
    }

    private static func fail(_ message: String) {
        let a = NSAlert()
        a.messageText = "O Akheth NTFS não foi desinstalado"
        a.informativeText = message
        a.runModal()
    }
}
