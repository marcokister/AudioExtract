#!/bin/bash
# Lädt den LAME-MP3-Encoder (Quellcode, LGPL) einmalig herunter, prüft die Prüfsumme und baut
# eine Universal-Bibliothek (arm64 + x86_64, ab macOS 13) nach .cache/lame.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="3.100"
SHA256="ddfe36cab873794038ae2c1210557ad34857a4b6bdc515785d1da9e175b1da1e"
URL="https://downloads.sourceforge.net/project/lame/lame/$VERSION/lame-$VERSION.tar.gz"
CACHE=".cache"; OUT="$CACHE/lame"; TARBALL="$CACHE/lame-$VERSION.tar.gz"
mkdir -p "$CACHE"

if [ ! -f "$TARBALL" ]; then
  echo "› Lade LAME $VERSION…"
  curl -fL --retry 3 -o "$TARBALL.part" "$URL"
  mv "$TARBALL.part" "$TARBALL"
fi
echo "$SHA256  $TARBALL" | shasum -a 256 -c - >/dev/null || { echo "✗ Prüfsumme von $TARBALL stimmt nicht"; exit 1; }

rm -rf "$OUT" "$CACHE/lame-build"; mkdir -p "$OUT/lib" "$OUT/include/lame" "$CACHE/lame-build"
for ARCH in arm64 x86_64; do
  echo "› Baue LAME für $ARCH…"
  SRC="$CACHE/lame-build/$ARCH"; mkdir -p "$SRC"
  tar -xzf "$TARBALL" -C "$SRC" --strip-components 1
  # Bekannter Fehler in 3.100: Symbol fehlt in der Exportliste, bricht nur beim dynamischen Bauen.
  sed -i '' '/lame_init_old/d' "$SRC/include/libmp3lame.sym"
  ( cd "$SRC" && CFLAGS="-arch $ARCH -O2 -mmacosx-version-min=13.0" LDFLAGS="-arch $ARCH" \
      ./configure --host="$( [ $ARCH = arm64 ] && echo aarch64 || echo x86_64 )-apple-darwin" \
      --disable-shared --enable-static --disable-frontend --disable-decoder --disable-gtktest \
      --prefix="$PWD/../install-$ARCH" >/dev/null && make -j"$(sysctl -n hw.ncpu)" >/dev/null && make install >/dev/null )
done
lipo -create "$CACHE/lame-build/install-arm64/lib/libmp3lame.a" "$CACHE/lame-build/install-x86_64/lib/libmp3lame.a" \
  -output "$OUT/lib/libmp3lame.a"
cp "$CACHE/lame-build/install-arm64/include/lame/lame.h" "$OUT/include/lame/"
rm -rf "$CACHE/lame-build"
echo "✓ LAME bereit: $OUT/lib/libmp3lame.a"
