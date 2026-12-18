# Software de terceiros · Third-party software

## ntfs-3g

**PT:** O [ntfs-3g](https://github.com/tuxera/ntfs-3g) (Tuxera e colaboradores) é software livre sob a **GPL versão 2 ou posterior**. Vem dentro da app como programas separados (`ntfs-3g`, `ntfs-3g.probe`, `mkntfs`, `ntfsfix`, em `Akheth.app/Contents/Resources/engine/`), com a licença (`COPYING`) e a origem exata (`SOURCE.txt`). O Akheth aplica-lhe duas alterações, em [`patches/`](patches), e compila-o com [`scripts/build-engine.sh`](scripts/build-engine.sh). Cada versão publicada leva também o código-fonte completo do ntfs-3g usado (`ntfs-3g-…-fonte.tar.gz`). O código do Akheth não é derivado do ntfs-3g: só o executa.

**EN:** [ntfs-3g](https://github.com/tuxera/ntfs-3g) (Tuxera and contributors) is free software under the **GPL version 2 or later**. It ships inside the app as separate programs (`ntfs-3g`, `ntfs-3g.probe`, `mkntfs`, `ntfsfix`, in `Akheth.app/Contents/Resources/engine/`), with its licence (`COPYING`) and exact origin (`SOURCE.txt`). Akheth applies two changes to it, in [`patches/`](patches), and builds it with [`scripts/build-engine.sh`](scripts/build-engine.sh). Each published release also carries the complete source code of the ntfs-3g it uses (`ntfs-3g-…-fonte.tar.gz`). Akheth's own code is not derived from ntfs-3g: it only runs it.

## macFUSE

**PT:** O [macFUSE](https://macfuse.github.io) (Benjamin Fleischer) **não vem na app**. O assistente descarrega o instalador oficial da página do macFUSE no GitHub, a pedido do utilizador, confirma a soma SHA-256 e a assinatura do autor, e abre-o no Instalador do macOS.

**EN:** [macFUSE](https://macfuse.github.io) (Benjamin Fleischer) is **not included in the app**. The assistant downloads the official installer from the macFUSE page on GitHub, at the user's request, checks its SHA-256 sum and the author's signature, and opens it in the macOS Installer.

---

O código do Akheth é MIT (ver [LICENSE](LICENSE)). · Akheth's code is MIT (see [LICENSE](LICENSE)).
