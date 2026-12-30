<div align="center">

<img src="docs/brand/AkhethLogo.png" alt="Akheth NTFS" width="120">

# A K H E T H &nbsp; N T F S

### Discos do Windows (NTFS), prontos para escrita no Mac.
*Windows (NTFS) drives, ready to write on the Mac.*

**Liga a pen ou o disco e escreve. Sem senha a cada disco, sem Terminal, sem extensão de kernel. Gratuito e livre.**<br>
*Plug in the drive and write. No password for every drive, no Terminal, no kernel extension. Free and open source.*

<br>

[![Descarregar](https://img.shields.io/badge/DESCARREGAR-v0.1.3-111111?style=for-the-badge&logo=apple&logoColor=white)](../../releases/latest)
[![Site](https://img.shields.io/badge/SITE-lestatpirate.github.io%2Fakheth-111111?style=for-the-badge&logo=github&logoColor=white)](https://lestatpirate.github.io/akheth/)
[![Licença](https://img.shields.io/badge/LICEN%C3%87A-MIT-111111?style=for-the-badge)](LICENSE)
[![Apoiar](https://img.shields.io/badge/APOIAR-PayPal-0070BA?style=for-the-badge&logo=paypal&logoColor=white)](https://paypal.me/lestat013)

[Português](#português) &nbsp;·&nbsp; [English](#english)

</div>

<br>

## Português

O macOS lê discos NTFS, o formato do Windows, mas não escreve neles. O **Akheth NTFS** é uma app de barra de menus que trata disso: quando ligas uma pen ou um disco externo NTFS, ele fica pronto para leitura e escrita, sozinho e sem pedir a senha.

*Akheth* vem de *akhet*, o horizonte na mitologia egípcia, onde o sol passa de um mundo para o outro. O ícone mostra esses dois mundos: o Mac e o Windows.

### Para que serve

- **Escrita automática.** Ligas o disco e ele aparece no Finder em leitura e escrita. Não há botão para carregar nem senha para escrever a cada disco.
- **Instalação guiada.** Um assistente verifica o que falta, descarrega o [macFUSE](https://macfuse.github.io) da página oficial, mostra onde autorizar a extensão e acaba a preparação. Sem Terminal nem Homebrew.
- **Formatar** discos em NTFS, exFAT, FAT32, APFS ou Mac OS Expandido.
- **Verificar e reparar** um NTFS com erros, ou que foi retirado sem ejetar, e voltar a pô-lo em escrita.
- **Etiquetas e cores do Finder** guardadas no próprio disco NTFS.
- **Seguro ao desligar.** O Akheth espera que a escrita termine antes de ejetar. Se arrancares um disco sem o ejetar, ele limpa a montagem que ficou para trás. Nunca monta o mesmo disco duas vezes.
- **Arranca com o Mac** e, a cada abertura, procura versões novas do Akheth e do macFUSE.
- **Ícone à escolha** no menu **Ícone**: o plano, o relevo em pedra ou uma imagem tua. Muda também o ícone da barra de menus.
- **Desinstalar** pela própria app, que tira o que instalou. O macFUSE fica, porque outras apps podem usá-lo.

### Porquê o Akheth NTFS

| | Akheth | Apps pagas<br><sub>Tuxera, Paragon, iBoysoft</sub> | Soluções gratuitas<br><sub>ntfs-3g pelo Terminal, Mounty</sub> |
|---|---|---|---|
| Preço | Gratuito | Licença ou subscrição | Gratuito |
| Código | Aberto (MIT) | Fechado | Aberto |
| Instalação | Assistente com um clique por passo | Instalador próprio | Terminal e Homebrew |
| Disco ligado | Pronto para escrita, sem senha | Pronto para escrita | Montar à mão ou com senha |
| Formatar e reparar | Sim | Sim | Pelo Terminal |
| Extensão de kernel | Não (FSKit) | Depende da app e da versão | Não (macFUSE) |

As apps pagas usam controladores próprios, em geral mais rápidos, e têm suporte comercial. O Akheth usa o motor livre [ntfs-3g](https://github.com/tuxera/ntfs-3g), o mesmo que a Tuxera publica em código aberto, sobre o macFUSE. É mais do que suficiente para pens e discos do dia a dia, e não custa nada.

### Instalação

1. Descarrega o `Akheth-0.1.3.dmg` da [última versão](../../releases/latest), abre-o e arrasta o Akheth para Aplicações. Precisa do **macOS 15.4 ou posterior**, Apple Silicon ou Intel.
2. A app não está notarizada pela Apple. Na primeira abertura, o macOS mostra «Akheth não aberto». Clica OK e vai a Definições do Sistema → Privacidade e Segurança → Segurança → **Abrir mesmo assim**.
3. Segue o assistente, que faz quatro passos:
   - Confirma o motor NTFS.
   - Instala o macFUSE. O instalador oficial pede a tua senha.
   - Ajuda a ligar a extensão «macFUSE» nas Definições. Às vezes é preciso reiniciar, e o assistente tem um botão para isso.
   - Instala a preparação automática, que pede a senha uma última vez.
4. Liga um disco NTFS. Na primeira vez, o macOS pergunta se o Akheth pode aceder a volumes amovíveis: carrega em **Permitir**. A partir daí, cada disco fica pronto sozinho.

### Como funciona

- O **ntfs-3g** (GPL, programa separado dentro da app) lê e escreve o NTFS. O **macFUSE**, com o backend FSKit da Apple, liga-o ao Finder sem extensão de kernel e sem baixar a segurança do Mac.
- Enquanto corre, o Akheth pede ao macOS que não monte os discos NTFS externos só em leitura, e monta-os ele próprio em escrita.
- O macOS só deixa as ferramentas da Apple abrirem discos externos. Por isso o Akheth abre o disco com o `authopen` da Apple e passa-o ao ntfs-3g.
- Um pequeno ajudante do sistema cria, para cada disco NTFS externo que ligas, uma autorização que só serve para esse disco. Apaga-a quando o desligas. É isso que evita a senha a cada disco.
- Os únicos pedidos de rede vão ao GitHub, para saber se há versões novas do Akheth e do macFUSE. O registo fica em `~/Library/Logs/Akheth.log`.

### Limitações

- Discos com **BitLocker** não são suportados.
- Se o Windows foi **hibernado** ou desligado com o «Arranque rápido», o disco fica só em leitura, para não perder dados. Desliga o Arranque rápido no Windows e encerra por completo.
- A reparação corrige o essencial (tabela de ficheiros e registo de alterações), mas não substitui o `chkdsk` do Windows, que o próprio Windows corre a seguir.
- A escrita pode ser mais lenta do que com os controladores comerciais.
- A interface está em português.

### Do mesmo autor

- **[Toth](https://lestatpirate.github.io/toth/pt/)**: captura, anota, grava e edita o ecrã no Mac, numa só app, gratuita e livre.
- **[Udjath Resolution](https://lestatpirate.github.io/udjath/pt/)**: muda a resolução do ecrã no Mac a partir da barra de menu, com reversão automática.

<br>

## English

macOS can read NTFS drives, the Windows format, but it cannot write to them. **Akheth NTFS** is a menu bar app that takes care of that: when you plug in an NTFS USB stick or external drive, it is ready for reading and writing, on its own and without asking for a password.

*Akheth* comes from *akhet*, the horizon of Egyptian mythology, where the sun passes from one world to the other. The icon shows those two worlds: the Mac and Windows.

### What it does

- **Automatic write access.** Plug in the drive and it shows up in the Finder, read and write. There is no button to press and no password to type for each drive.
- **Guided setup.** An assistant checks what is missing, downloads [macFUSE](https://macfuse.github.io) from its official page, shows where to allow the extension and finishes the setup. No Terminal, no Homebrew.
- **Format** drives as NTFS, exFAT, FAT32, APFS or Mac OS Extended.
- **Check and repair** an NTFS volume with errors, or one that was unplugged without ejecting, and put it back in write mode.
- **Finder tags and colours** stored on the NTFS drive itself.
- **Safe unplugging.** Akheth waits for writes to finish before ejecting. If you pull a drive without ejecting it, it cleans up the mount left behind. It never mounts the same drive twice.
- **Starts with the Mac** and, each time it opens, looks for new versions of Akheth and macFUSE.
- **Your choice of icon** in the **Ícone** menu: the flat one, the stone relief or an image of your own. It also changes the menu bar icon.
- **Uninstall** from the app itself, which removes what it installed. macFUSE stays, because other apps may use it.

### Why Akheth NTFS

| | Akheth | Paid apps<br><sub>Tuxera, Paragon, iBoysoft</sub> | Free options<br><sub>ntfs-3g from the Terminal, Mounty</sub> |
|---|---|---|---|
| Price | Free | Licence or subscription | Free |
| Code | Open (MIT) | Closed | Open |
| Setup | Assistant, one click per step | Own installer | Terminal and Homebrew |
| Drive plugged in | Ready to write, no password | Ready to write | Mount by hand or with a password |
| Format and repair | Yes | Yes | From the Terminal |
| Kernel extension | No (FSKit) | Depends on the app and version | No (macFUSE) |

The paid apps use their own drivers, usually faster, and come with commercial support. Akheth uses the free [ntfs-3g](https://github.com/tuxera/ntfs-3g) engine, the one Tuxera publishes as open source, on top of macFUSE. It is more than enough for everyday USB sticks and drives, and it costs nothing.

### Install

1. Download `Akheth-0.1.3.dmg` from the [latest release](../../releases/latest), open it and drag Akheth to Applications. It needs **macOS 15.4 or later**, on Apple Silicon or Intel.
2. The app is not notarized by Apple. On first launch macOS shows “Akheth Not Opened”. Click Done and go to System Settings → Privacy & Security → Security → **Open Anyway**.
3. Follow the assistant, which takes four steps:
   - It checks the NTFS engine.
   - It installs macFUSE. The official installer asks for your password.
   - It helps you turn on the “macFUSE” extension in Settings. Sometimes a restart is needed, and the assistant has a button for that.
   - It installs automatic preparation, which asks for your password one last time.
4. Plug in an NTFS drive. The first time, macOS asks whether Akheth may access removable volumes: click **Allow**. From then on, every drive is ready on its own.

### How it works

- **ntfs-3g** (GPL, a separate program inside the app) reads and writes NTFS. **macFUSE**, with Apple's FSKit backend, connects it to the Finder without a kernel extension and without lowering the Mac's security.
- While it runs, Akheth asks macOS not to mount external NTFS drives read-only, and mounts them itself for writing.
- macOS only lets Apple's own tools open external disks. So Akheth opens the disk with Apple's `authopen` and hands it to ntfs-3g.
- A small system helper creates, for each external NTFS drive you plug in, an authorization that only works for that drive. It deletes it when you unplug the drive. That is what avoids the password for every drive.
- The only network requests go to GitHub, to check for new versions of Akheth and macFUSE. The log is kept in `~/Library/Logs/Akheth.log`.

### Limitations

- Drives with **BitLocker** are not supported.
- If Windows was **hibernated** or shut down with “Fast Startup”, the drive stays read-only so no data is lost. Turn off Fast Startup in Windows and shut down completely.
- Repair fixes the essentials (file table and change journal), but it does not replace Windows' `chkdsk`, which Windows runs afterwards by itself.
- Writing can be slower than with the commercial drivers.
- The interface is in Portuguese.

### By the same author

- **[Toth](https://lestatpirate.github.io/toth/)**: capture, annotate, record and edit your screen on the Mac, in one free, open-source app.
- **[Udjath Resolution](https://lestatpirate.github.io/udjath/)**: switch your Mac's display resolution from the menu bar, with automatic revert.

<br>

## Desenvolvimento · Development

Swift 6 e SwiftUI, sem dependências externas. / Swift 6 and SwiftUI, no external dependencies.

```bash
git clone https://github.com/LestatPirate/akheth.git
cd akheth
./scripts/build-engine.sh     # compila o ntfs-3g com os patches (precisa do macFUSE e de autotools)
./scripts/build-app.sh        # gera dist/Akheth.app e o DMG
dist/Akheth.app/Contents/MacOS/Akheth --selftest   # autoteste, sem alterar nada
```

- [`Sources/Akheth/Volumes.swift`](Sources/Akheth/Volumes.swift): deteta, monta, ejeta e repara os discos.
- [`Sources/Akheth/Helper.swift`](Sources/Akheth/Helper.swift): o ajudante do sistema e as autorizações por disco.
- [`Sources/Akheth/Dependencies.swift`](Sources/Akheth/Dependencies.swift) e [`SetupView.swift`](Sources/Akheth/SetupView.swift): o assistente.
- [`Sources/Akheth/Formatter.swift`](Sources/Akheth/Formatter.swift): formatar discos.
- [`patches/`](patches): as duas alterações ao ntfs-3g (abrir um disco já aberto, `/dev/fd/N`).
- [`scripts/build-site.py`](scripts/build-site.py): gera o site (`docs/`). Correr depois de publicar a versão.

## Licença · License

Código do Akheth: [MIT](LICENSE) © 2026 Alex Felizardo. O ntfs-3g incluído é GPL: ver [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Nome e logótipo: ver [TRADEMARKS.md](TRADEMARKS.md).
