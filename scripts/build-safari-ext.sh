#!/bin/bash
# Fabrique l'extension Safari « SecureeTech Protection » (dossier SafariExtension/)
# sous forme d'extension d'application (.appex), à ranger dans OptiMac.app/Contents/PlugIns.
# Usage : scripts/build-safari-ext.sh <dossier de sortie>
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$1"
VERSION="${VERSION:-1.0}"; BUILD="${BUILD:-1}"
W="$(mktemp -d)"

# 1. Projet Xcode généré par l'outil d'Apple à partir de l'extension web
xcrun safari-web-extension-converter "$ROOT/SafariExtension" --project-location "$W" \
  --app-name "OptiMac" --bundle-identifier com.secureetech.optimac \
  --macos-only --copy-resources --no-open --no-prompt --force >"$W/convert.log" 2>&1 \
  || { cat "$W/convert.log"; echo "ERREUR : conversion de l'extension Safari"; exit 1; }
grep -i "warning" "$W/convert.log" || true
PROJ="$(find "$W" -name '*.xcodeproj' -maxdepth 3 | head -1)"
TARGET="$(xcodebuild -list -json -project "$PROJ" | python3 -c 'import json,sys; print([t for t in json.load(sys.stdin)["project"]["targets"] if t.endswith("Extension")][0])')"
echo "Cible : $TARGET"

# 2. Compilation de la seule extension (Intel + Apple Silicon, macOS 11+), signée ensuite avec OptiMac
xcodebuild -project "$PROJ" -target "$TARGET" -configuration Release \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET=11.0 \
  PRODUCT_BUNDLE_IDENTIFIER=com.secureetech.optimac.Extension \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY="" SYMROOT="$W/build" >"$W/xcodebuild.log" 2>&1 \
  || { tail -60 "$W/xcodebuild.log"; echo "ERREUR : compilation de l'extension Safari"; exit 1; }
APPEX="$(find "$W/build" -name '*.appex' -maxdepth 3 | head -1)"
[ -n "$APPEX" ] || { echo "ERREUR : extension .appex introuvable"; exit 1; }

# 3. Même version qu'OptiMac, nom lisible dans Safari
PL="$APPEX/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$PL"
plutil -replace CFBundleVersion -string "$BUILD" "$PL"
plutil -replace CFBundleDisplayName -string "SecureeTech Protection" "$PL"
plutil -extract NSExtension.NSExtensionPointIdentifier raw "$PL"
lipo -info "$APPEX/Contents/MacOS/"*

mkdir -p "$OUT"
rm -rf "$OUT/SecureeTech Protection.appex"
cp -R "$APPEX" "$OUT/SecureeTech Protection.appex"
rm -rf "$W"
echo "Extension Safari prête : $OUT/SecureeTech Protection.appex"
