#!/bin/bash
# Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
# Gera dist/Akheth.app e dist/Akheth-<versão>.dmg. Assinatura ad hoc, salvo se SIGN_IDENTITY estiver definida.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-0.1.3}"; BUILD="${BUILD:-1}"; SIGN="${SIGN_IDENTITY:-}"
# Identidade estável: o macOS lembra as permissões (por exemplo, acesso a volumes amovíveis) entre versões.
# Por omissão, a local «Akheth Release Signing» (porta-chaves próprio, fora do repositório; cópia em ~/.akheth-signing); senão ad hoc.
KC_ARGS=()
if [ -z "$SIGN" ]; then
  SIGN="-"; KC="$HOME/Library/Keychains/akheth-signing.keychain-db"
  if [ -f "$KC" ] && security unlock-keychain -p "${AKHETH_SIGN_KEYCHAIN_PASSWORD:-akhethkc}" "$KC" 2>/dev/null; then
    FOUND="$(security find-identity -p codesigning "$KC" 2>/dev/null || true)"
    case "$FOUND" in *"Akheth Release Signing"*) SIGN="Akheth Release Signing"; KC_ARGS=(--keychain "$KC") ;; esac
  fi
fi
echo "==> Assinatura: ${SIGN/#-/ad hoc}"
APP=dist/Akheth.app
[ -x engine/ntfs-3g ] && [ -x engine/ntfsfix ] || ./scripts/build-engine.sh
[ -f Resources/Akheth.icns ] && [ -f icons/AppIcon-Plano.png ] || swift scripts/make-icons.swift
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Akheth"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/engine"
cp "$BIN" "$APP/Contents/MacOS/"; cp Resources/Akheth.icns LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
# Nome mostrado no Finder, no Dock e nos avisos do macOS: «Akheth NTFS» (o ficheiro continua Akheth.app: arranque com o Mac e ajudante).
for l in pt en; do mkdir -p "$APP/Contents/Resources/$l.lproj"; printf '"CFBundleDisplayName" = "Akheth NTFS";\n"CFBundleName" = "Akheth NTFS";\n' > "$APP/Contents/Resources/$l.lproj/InfoPlist.strings"; done
mkdir -p "$APP/Contents/Resources/icons"; cp icons/AppIcon-Plano.png icons/AppIcon-Relevo.png "$APP/Contents/Resources/icons/"
cp engine/{ntfs-3g,ntfs-3g.probe,mkntfs,ntfsfix,COPYING,SOURCE.txt} "$APP/Contents/Resources/engine/"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>pt</string>
<key>CFBundleExecutable</key><string>Akheth</string>
<key>CFBundleIdentifier</key><string>io.github.lestatpirate.akheth</string>
<key>CFBundleName</key><string>Akheth</string>
<key>CFBundleDisplayName</key><string>Akheth</string>
<key>LSHasLocalizedDisplayName</key><true/>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Akheth</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>LSMinimumSystemVersion</key><string>15.4</string>
<key>LSUIElement</key><true/>
<key>NSHumanReadableCopyright</key><string>© 2026 Alex Felizardo. Licença MIT.</string>
</dict></plist>
P
for b in "$APP"/Contents/Resources/engine/{ntfs-3g,ntfs-3g.probe,mkntfs,ntfsfix}; do codesign -f ${KC_ARGS[@]+"${KC_ARGS[@]}"} -s "$SIGN" "$b"; done
codesign -f ${KC_ARGS[@]+"${KC_ARGS[@]}"} -s "$SIGN" "$APP"; codesign --verify --strict --deep "$APP"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
cp -R "$APP" "$W/"; ln -s /Applications "$W/Applications"
hdiutil create -quiet -ov -volname "Akheth NTFS" -srcfolder "$W" -format UDZO "dist/Akheth-$VERSION.dmg"
shasum -a 256 "dist/Akheth-$VERSION.dmg"
