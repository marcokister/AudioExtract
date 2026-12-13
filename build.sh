#!/bin/bash
# Baut AudioExtract.app (Universal: Apple Silicon + Intel), signiert ad-hoc und erstellt eine DMG.
# Benötigt nur die Xcode Command Line Tools (xcode-select --install).
# MP3: Tools/build_lame.sh baut einmalig den LAME-Encoder nach .cache/lame (wird automatisch aufgerufen).
set -euo pipefail
cd "$(dirname "$0")"

VERSION="1.0.0"
APP="build/AudioExtract.app"
MIN_OS="13.0"
LAME=".cache/lame"

if [ ! -f "$LAME/lib/libmp3lame.a" ]; then
  Tools/build_lame.sh || echo "⚠︎ LAME nicht verfügbar – App wird ohne MP3 gebaut."
fi
LAME_FLAGS=()
if [ -f "$LAME/lib/libmp3lame.a" ]; then
  LAME_FLAGS=(-D HAVE_LAME -import-objc-header Sources/LameBridge.h -Xcc -I"$LAME/include" -L"$LAME/lib" -lmp3lame)
fi

rm -rf build && mkdir -p build/obj "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "› Kompiliere (arm64 + x86_64)…"
for ARCH in arm64 x86_64; do
  swiftc -O -target "$ARCH-apple-macos$MIN_OS" ${LAME_FLAGS[@]+"${LAME_FLAGS[@]}"} Sources/*.swift -o "build/obj/AudioExtract-$ARCH" 2>&1 \
    | grep -v "libswiftCompatibilityPacks" || true
  test -f "build/obj/AudioExtract-$ARCH"
done
lipo -create build/obj/AudioExtract-arm64 build/obj/AudioExtract-x86_64 -output "$APP/Contents/MacOS/AudioExtract"

echo "› Erzeuge App-Symbol…"
swiftc -O Tools/make_icon/main.swift -o build/obj/make_icon
build/obj/make_icon build/obj/icon_1024.png
ICONSET=build/obj/AppIcon.iconset; mkdir -p "$ICONSET"
for S in 16 32 128 256 512; do
  sips -z $S $S build/obj/icon_1024.png --out "$ICONSET/icon_${S}x${S}.png" >/dev/null
  sips -z $((S*2)) $((S*2)) build/obj/icon_1024.png --out "$ICONSET/icon_${S}x${S}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

sed "s/__VERSION__/$VERSION/g; s/__MIN_OS__/$MIN_OS/g" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "› Signiere ad-hoc…"
xattr -cr "$APP"
codesign --force --deep --sign - --options runtime "$APP"
codesign --verify --strict "$APP"

echo "› Erstelle DMG…"
STAGE=build/dmg; mkdir -p "$STAGE"
ditto --norsrc --noextattr "$APP" "$STAGE/AudioExtract.app"
xattr -cr "$STAGE/AudioExtract.app"
codesign --verify --deep --strict "$STAGE/AudioExtract.app"
ln -s /Applications "$STAGE/Programme"
cp "Bitte zuerst lesen.txt" "$STAGE/"
hdiutil create -volname "AudioExtract" -srcfolder "$STAGE" -ov -format UDZO "build/AudioExtract-$VERSION.dmg" >/dev/null
( cd build && ditto -c -k --keepParent AudioExtract.app "AudioExtract-$VERSION.zip" )

echo "✓ Fertig: build/AudioExtract.app, build/AudioExtract-$VERSION.dmg, build/AudioExtract-$VERSION.zip"
