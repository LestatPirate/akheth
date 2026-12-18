// Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
import SwiftUI

struct FormatView: View {
    @State private var disks: [PhysicalDisk] = []
    @State private var selected: PhysicalDisk?
    @State private var name = "SEM NOME"
    @State private var format: DiskFormat = .ntfs
    @State private var understood = false
    @State private var working: String?
    @State private var result: String?
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                if disks.isEmpty {
                    Text("Liga um disco externo ou uma pen.").foregroundStyle(.secondary)
                } else {
                    Picker("Disco", selection: $selected) {
                        ForEach(disks) { d in Text("\(d.name) · \(d.size.formatted(.byteCount(style: .file)))").tag(Optional(d)) }
                    }
                }
                TextField("Nome", text: $name)
                Picker("Formato", selection: $format) { ForEach(DiskFormat.allCases) { Text($0.rawValue).tag($0) } }
                Text(format.note).font(.callout).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Percebo que tudo o que está neste disco vai ser apagado.", isOn: $understood)
                HStack {
                    if let w = working { ProgressView().controlSize(.small); Text(w) }
                    if let r = result { Label(r, systemImage: failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").foregroundStyle(failed ? .red : .green) }
                    Spacer()
                    Button("Atualizar lista") { Task { await load() } }.disabled(working != nil)
                    Button("Apagar e formatar", role: .destructive) { Task { await run() } }
                        .disabled(selected == nil || !understood || working != nil)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 430)
        .task { await load() }
    }

    private func load() async {
        disks = await Formatter.externalDisks()
        if !disks.contains(where: { $0 == selected }) { selected = disks.first }
    }

    private func run() async {
        guard let d = selected else { return }
        result = nil; failed = false; working = "A preparar…"
        do {
            try await Formatter.format(d, name: name, as: format) { working = $0 }
            result = "«\(format.cleanName(name))» está pronto em \(format.rawValue)."
        } catch {
            failed = true; result = error.localizedDescription
        }
        working = nil; understood = false
        await load()
    }
}
