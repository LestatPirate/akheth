#!/bin/bash
# Copyright © 2026 Alex Felizardo. Licença MIT: ver LICENSE.
# Compila o ntfs-3g (GPLv2, programa separado) em engine/, universal, contra a libfuse do macFUSE instalado.
# Precisa de: macFUSE e `brew install autoconf automake libtool pkgconf`.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TAG=2026.11.30
[ -f /usr/local/lib/pkgconfig/fuse.pc ] || { echo "Instala primeiro o macFUSE."; exit 1; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
git clone -q --depth 1 --branch "$TAG" https://github.com/tuxera/ntfs-3g.git "$W/src"
COMMIT="$(git -C "$W/src" rev-parse HEAD)"
for p in "$ROOT"/patches/*.patch; do patch -s -d "$W/src" -p1 < "$p"; done
mkdir "$W/m4" "$W/pc"
# A cifra EFS fica de fora: basta a macro existir.
printf '%s\n' 'AC_DEFUN([AM_PATH_LIBGCRYPT],[ifelse([$3],,[:],[$3])])' > "$W/m4/libgcrypt.m4"
cp /usr/local/lib/pkgconfig/fuse.pc "$W/pc/"
BREW="$(brew --prefix)"
export PATH="$BREW/opt/libtool/libexec/gnubin:$PATH" ACLOCAL_PATH="$W/m4:$BREW/share/aclocal" PKG_CONFIG_PATH="$W/pc"
export CFLAGS="-O2 -arch arm64 -arch x86_64 -mmacosx-version-min=15.4" LDFLAGS="-arch arm64 -arch x86_64 -mmacosx-version-min=15.4"
cd "$W/src"
{ ./autogen.sh && ./configure --with-fuse=external --disable-fuse3 --disable-shared --enable-static --disable-ldconfig --disable-crypto && make -j"$(sysctl -n hw.ncpu)"; } > "$W/log" 2>&1 || { tail -30 "$W/log"; exit 1; }
mkdir -p "$ROOT/engine"
for b in src/ntfs-3g src/ntfs-3g.probe ntfsprogs/mkntfs ntfsprogs/ntfsfix; do
  strip -o "$ROOT/engine/$(basename "$b")" "$b"; codesign -f -s - "$ROOT/engine/$(basename "$b")" 2>/dev/null
done
cp COPYING "$ROOT/engine/COPYING"
printf 'ntfs-3g %s (https://github.com/tuxera/ntfs-3g/tree/%s)\ncom as alterações em patches/ do Akheth (abrir um dispositivo já aberto, /dev/fd/N).\nCompilado com scripts/build-engine.sh: https://github.com/LestatPirate/akheth\n' "$TAG" "$COMMIT" > "$ROOT/engine/SOURCE.txt"
lipo -archs "$ROOT/engine/ntfs-3g"
