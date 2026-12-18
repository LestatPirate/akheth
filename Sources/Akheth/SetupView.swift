// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import SwiftUI

extension Color {
    static let night = Color(red: 0.063, green: 0.110, blue: 0.231)
    static let deep = Color(red: 0.039, green: 0.071, blue: 0.161)
    static let gold = Color(red: 0.953, green: 0.800, blue: 0.424)
}

struct Pill: ButtonStyle {
    var primary = true
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).padding(.vertical, 8)
            .foregroundStyle(primary ? Color.deep : .white)
            .background(Capsule().fill(primary ? Color.gold : .white.opacity(0.14)))
            .opacity(c.isPressed ? 0.7 : 1)
    }
}

/// Os dois mundos do ícone: o sol sobe à medida que os passos ficam prontos.
struct Horizon: View {
    let progress: Double
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                split(Color(red: 0.953, green: 0.890, blue: 0.753), Color(red: 0.071, green: 0.129, blue: 0.290))
                split(Color(red: 0.851, green: 0.349, blue: 0.169), Color(red: 0.949, green: 0.780, blue: 0.361))
                    .frame(width: 84, height: 84).clipShape(Circle())
                    .position(x: w / 2, y: h * (1.02 - 0.64 * progress))
                split(Color(red: 0.788, green: 0.561, blue: 0.290), Color(red: 0.184, green: 0.435, blue: 0.659))
                    .clipShape(hills(w, h))
            }
        }
        .clipped()
        .animation(.spring(duration: 0.9), value: progress)
        .accessibilityHidden(true)
    }
    private func split(_ a: Color, _ b: Color) -> some View { HStack(spacing: 0) { a; b } }
    private func hills(_ w: CGFloat, _ h: CGFloat) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: h * 0.92))
            p.addCurve(to: CGPoint(x: w * 0.5, y: h * 0.86), control1: CGPoint(x: w * 0.24, y: h * 0.12), control2: CGPoint(x: w * 0.36, y: h * 0.86))
            p.addCurve(to: CGPoint(x: w, y: h * 0.92), control1: CGPoint(x: w * 0.64, y: h * 0.86), control2: CGPoint(x: w * 0.76, y: h * 0.12))
            p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.closeSubpath()
        }
    }
}

struct StepRow<Actions: View>: View {
    let title: String, detail: String, state: StepState
    @ViewBuilder var actions: Actions
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            badge.frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(.white.opacity(0.72)).fixedSize(horizontal: false, vertical: true)
                switch state {
                case .working(let t, let p):
                    Text(t).font(.system(size: 13)).foregroundStyle(Color.gold)
                    Capsule().fill(.white.opacity(0.15)).frame(height: 5).overlay(alignment: .leading) {
                        GeometryReader { g in Capsule().fill(Color.gold).frame(width: g.size.width * (p ?? 1)).opacity(p == nil ? 0.5 : 1) }
                    }
                case .failed(let t):
                    Text(t).font(.system(size: 13)).foregroundStyle(Color(red: 1, green: 0.62, blue: 0.52)).fixedSize(horizontal: false, vertical: true)
                default: EmptyView()
                }
                actions
            }
            Spacer(minLength: 0)
        }
        .padding(16).background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.07)))
        .opacity(state == .waiting ? 0.5 : 1)
        .accessibilityElement(children: .contain)
    }
    @ViewBuilder private var badge: some View {
        switch state {
        case .ok: Image(systemName: "checkmark.circle.fill").resizable().foregroundStyle(Color.gold).accessibilityLabel("Pronto")
        case .failed: Image(systemName: "exclamationmark.circle.fill").resizable().foregroundStyle(Color(red: 1, green: 0.5, blue: 0.4)).accessibilityLabel("Erro")
        case .working, .checking: Image(systemName: "ellipsis.circle").resizable().foregroundStyle(Color.gold).accessibilityLabel("Em curso")
        case .todo, .waiting: Image(systemName: "circle").resizable().foregroundStyle(.white.opacity(0.45)).accessibilityLabel("Por fazer")
        }
    }
}

struct SetupView: View {
    @ObservedObject var deps: Dependencies
    var finish: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            Horizon(progress: Double(deps.doneCount) / 4).frame(height: 150)
            VStack(spacing: 14) {
                VStack(spacing: 5) {
                    Text(deps.ready ? "Está tudo pronto" : "Vamos preparar o teu Mac").font(.system(size: 26, weight: .bold))
                    Text(deps.ready ? "Liga um disco NTFS: o Akheth prepara-o para escrita sozinho."
                                    : "Faltam poucos passos para usares discos do Windows no Mac.")
                        .font(.system(size: 14)).foregroundStyle(.white.opacity(0.75))
                }
                StepRow(title: "Motor NTFS", detail: "O ntfs-3g, que lê e escreve NTFS. Já vem dentro do Akheth.", state: deps.engine) {}
                StepRow(title: "macFUSE", detail: fuseDetail, state: deps.fuse) {
                    if showInstall {
                        HStack {
                            Button(deps.fuseInstalled == nil ? "Descarregar e instalar" : "Atualizar agora") { Task { await deps.installFuse() } }
                                .buttonStyle(Pill(primary: deps.fuse != .ok))
                            Link("Sobre o macFUSE", destination: URL(string: "https://macfuse.github.io")!).font(.system(size: 13)).tint(.gold)
                        }.padding(.top, 4)
                    }
                }
                StepRow(title: "Autorizar a extensão", detail: extDetail, state: deps.ext) {
                    if deps.ext != .ok && deps.ext != .waiting && deps.ext != .checking {
                        HStack {
                            if deps.needsRestart {
                                Button("Reiniciar o Mac") { deps.restartMac() }.buttonStyle(Pill())
                                Button("Abrir as Definições") { deps.openExtensionSettings() }.buttonStyle(Pill(primary: false))
                            } else {
                                Button("Abrir as Definições") { deps.openExtensionSettings() }.buttonStyle(Pill())
                                Button("Reiniciar o Mac") { deps.restartMac() }.buttonStyle(Pill(primary: false))
                            }
                        }.padding(.top, 4)
                    }
                }
                StepRow(title: "Preparação automática", detail: deps.helper == .ok
                        ? "Cada disco NTFS que ligares fica pronto para escrita, sem pedir nada."
                        : Helper.installedVersionDiffers ? "Há uma versão nova do ajudante. Atualiza-o (pede a senha uma vez)."
                          : "Instala-se uma vez e pede a tua senha só agora. Depois, cada disco NTFS que ligares fica pronto para escrita sozinho.",
                        state: deps.helper) {
                    if deps.helper == .todo || { if case .failed = deps.helper { return true }; return false }() {
                        Button(Helper.installedVersionDiffers ? "Atualizar" : "Instalar") { Task { await deps.installHelper() } }.buttonStyle(Pill()).padding(.top, 4)
                    }
                }
                if let r = deps.rival {
                    Label("O \(r) está instalado e pode disputar os mesmos discos. Desliga-o antes de montares discos com o Akheth.", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13)).foregroundStyle(Color.gold).fixedSize(horizontal: false, vertical: true)
                }
                if let u = deps.appUpdate {
                    HStack { Text("Há uma versão nova do Akheth: \(u.version.description)"); Link("Ver e descarregar", destination: u.html_url).tint(.gold) }.font(.system(size: 13))
                }
                if let n = deps.updateNote { Text(n).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)) }
                HStack {
                    Button("Verificar outra vez") { Task { await deps.checkAll() } }.buttonStyle(Pill(primary: false)).disabled(deps.busy)
                    Button("Desinstalar…") { Uninstaller.confirmAndRun() }.buttonStyle(.plain)
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.55)).disabled(deps.busy).padding(.leading, 6)
                    Spacer()
                    if deps.ready { Button("Concluir") { finish() }.buttonStyle(Pill()).keyboardShortcut(.defaultAction) }
                }.padding(.top, 2)
            }
            .padding(24).background(Color.deep)
        }
        .frame(width: 540).foregroundStyle(.white)
        .background(LinearGradient(colors: [.night, .deep], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
        .task(id: deps.ext) {
            // Enquanto falta a autorização, espreita de 2 em 2 segundos: a pessoa está nas Definições.
            while !Task.isCancelled, deps.ext == .todo, !deps.needsRestart {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { await deps.checkExtension() }
            }
        }
    }

    private var extDetail: String {
        if deps.ext == .ok { return "A extensão do macFUSE está ativa." }
        if deps.needsRestart { return "As extensões já estão ligadas, mas o macOS só as encontra depois de reiniciar. Guarda o teu trabalho e reinicia; depois abre o Akheth outra vez." }
        return "Nas Definições, em Extensões de sistemas de ficheiros, liga «macFUSE» e «macFUSE (local)». O Akheth confirma sozinho. Se já estão ligadas e nada muda, reinicia o Mac."
    }

    private var showInstall: Bool {
        switch deps.fuse { case .todo, .failed: return true; case .ok: return deps.fuseHasUpdate; default: return false }
    }
    private var fuseDetail: String {
        let new = deps.fuseLatest?.version.description
        guard let i = deps.fuseInstalled else { return "Liga o motor NTFS ao Finder, sem mexer no kernel. Gratuito, de Benjamin Fleischer." }
        if i < Dependencies.minFuse { return "Tens a versão \(i). O Akheth precisa da \(Dependencies.minFuse) ou mais recente, que protege melhor os teus ficheiros." }
        return deps.fuseHasUpdate ? "Tens a versão \(i). Já existe a \(new ?? "")." : "Versão \(i) instalada."
    }
}
