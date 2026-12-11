#!/bin/bash
# Compila Snap Assist, crea un bundle .app autonomo e genera un DMG installabile.
#
#   ./scripts/build-app.sh                   # build release + SnapAssist.dmg
#   ./scripts/build-app.sh debug             # build debug + SnapAssist.dmg
#   ./scripts/build-app.sh release install   # copia anche in ~/Applications
#   UNIVERSAL=1 ./scripts/build-app.sh       # binario universale arm64 + x86_64
#                                            # (usato da scripts/release.sh)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
INSTALL="${2:-}"

if [ "$CONFIG" = "install" ]; then
    CONFIG="release"
    INSTALL="install"
fi

APP="$ROOT/dist/SnapAssist.app"
mkdir -p "$ROOT/dist"

if [ "${UNIVERSAL:-0}" = "1" ]; then
    # Una build per architettura e poi lipo: funziona anche con i soli
    # Command Line Tools (swift build --arch multipli richiede Xcode).
    MIN_MACOS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$ROOT/Resources/Info.plist")"
    SLICES=()
    for arch in arm64 x86_64; do
        triple="$arch-apple-macosx$MIN_MACOS"
        echo "▸ Build ($CONFIG, $arch)…"
        swift build -c "$CONFIG" --triple "$triple"
        SLICES+=("$(swift build -c "$CONFIG" --triple "$triple" --show-bin-path)/SnapAssist")
    done
    BIN="$ROOT/dist/SnapAssist-universal"
    lipo -create "${SLICES[@]}" -output "$BIN"
    echo "  Architetture: $(lipo -archs "$BIN")"
else
    echo "▸ Build ($CONFIG)…"
    swift build -c "$CONFIG"
    BIN="$(swift build -c "$CONFIG" --show-bin-path)/SnapAssist"
fi

echo "▸ Creo il bundle…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SnapAssist"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# Icona dell'app (generata da scripts/make-icon.swift).
ICON_TMP="$(mktemp -d)"
swift "$ROOT/scripts/make-icon.swift" "$ICON_TMP" >/dev/null
iconutil -c icns "$ICON_TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICON_TMP"

if [ -f "$ROOT/LICENSE" ]; then
    cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE.txt"
fi

# Localizzazioni (italiano/inglese, la lingua la sceglie macOS).
for lproj in "$ROOT"/Resources/*.lproj; do
    if [ -d "$lproj" ]; then
        cp -R "$lproj" "$APP/Contents/Resources/"
    fi
done

# Firma: se esiste l'identità locale creata da scripts/setup-signing.sh la
# usiamo (stabile tra le build, i permessi TCC restano validi); altrimenti
# firma ad-hoc, che cambia a ogni compilazione.
SIGN_IDENTITY="Snap Assist Local Signing"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$ROOT/Resources/Info.plist")"
SIGN_KEYCHAIN="$HOME/Library/Application Support/SnapAssist/Signing/SnapAssist.keychain-db"

signed=0
if [ -f "$SIGN_KEYCHAIN" ]; then
    security unlock-keychain -p snapassist "$SIGN_KEYCHAIN" >/dev/null 2>&1 || true
    # codesign trova la chiave privata solo nei portachiavi della lista di
    # ricerca dell'utente: aggiungiamo il nostro se manca.
    if ! security list-keychains -d user | grep -qF "$SIGN_KEYCHAIN"; then
        existing=()
        while IFS= read -r keychain; do
            keychain="${keychain//\"/}"
            keychain="$(echo "$keychain" | sed 's/^ *//')"
            [ -n "$keychain" ] && existing+=("$keychain")
        done < <(security list-keychains -d user)
        security list-keychains -d user -s "${existing[@]}" "$SIGN_KEYCHAIN"
    fi
    # Il certificato è autofirmato (non "trusted"): va indicato con la sua
    # impronta SHA-1, per nome codesign non lo considera valido.
    SIGN_HASH="$(security find-identity -p codesigning "$SIGN_KEYCHAIN" \
        | awk -v name="\"$SIGN_IDENTITY\"" '$0 ~ name { print $2; exit }')"
    if [ -n "$SIGN_HASH" ] && codesign --force --sign "$SIGN_HASH" \
        --identifier "$BUNDLE_ID" "$APP" >/dev/null 2>&1; then
        signed=1
        echo "  Firma: identità locale stabile ($SIGN_HASH)"
    fi
fi

if [ "$signed" = "0" ]; then
    codesign --force --sign - --identifier "$BUNDLE_ID" "$APP" >/dev/null 2>&1 || true
    echo "  Firma: ad-hoc (esegui scripts/setup-signing.sh per una firma stabile)"
fi
touch "$APP"

echo "✓ Creato: $APP"

DMG="$ROOT/dist/SnapAssist.dmg"
DMG_STAGE="$(mktemp -d "${TMPDIR:-/tmp}/snapassist-dmg.XXXXXX")"
trap 'rm -rf "$DMG_STAGE"' EXIT

echo "▸ Creo il DMG installabile…"
ditto "$APP" "$DMG_STAGE/SnapAssist.app"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create \
    -volname "Snap Assist" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null
echo "✓ Creato: $DMG"

if [ "$INSTALL" = "install" ]; then
    DEST="$HOME/Applications/SnapAssist.app"
    mkdir -p "$HOME/Applications"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    echo "✓ Installato: $DEST"
    echo "  Apri con: open \"$DEST\""
else
    echo "  Apri con: open \"$APP\""
fi
echo "  Per installare: apri il DMG e trascina SnapAssist.app su Applications."
