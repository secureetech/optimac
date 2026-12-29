#!/bin/bash
# Fabrique OptiMac.app (universelle Intel + Apple Silicon) puis OptiMac.dmg.
set -euo pipefail
VERSION="${VERSION:-1.3.1}"
BUILD="${BUILD:-1}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

swift build -c release --arch arm64 --arch x86_64 2>&1 | tee build.log
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/OptiMac"

APP="dist/OptiMac.app"
rm -rf dist && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks" "$APP/Contents/Helpers"

# Moteur de détection YARA : compilé pour Intel et Apple Silicon, compatible macOS 11, sans dépendance extérieure.
# (gardé dans .cache/ entre deux compilations)
YARA_VERSION="4.5.4"
YARA_BIN="$ROOT/.cache/yara-$YARA_VERSION/yara"
if [ ! -x "$YARA_BIN" ]; then
  command -v autoconf >/dev/null && command -v automake >/dev/null && command -v glibtoolize >/dev/null || brew install autoconf automake libtool pkg-config
  W="$(mktemp -d)"
  git clone -q --depth 1 -b "v$YARA_VERSION" https://github.com/VirusTotal/yara "$W/yara"
  (cd "$W/yara" && ./bootstrap.sh >/dev/null)
  for A in arm64 x86_64; do
    mkdir "$W/$A"
    H="$A"; [ "$A" = arm64 ] && H=aarch64
    (cd "$W/$A" && "$W/yara/configure" --host="$H-apple-darwin" --disable-shared --enable-static --enable-macho \
        CFLAGS="-arch $A -mmacosx-version-min=11.0 -O2" LDFLAGS="-arch $A -mmacosx-version-min=11.0" >configure.log \
      && make -j4 >make.log 2>&1) || { tail -40 "$W/$A/configure.log" "$W/$A/make.log"; echo "ERREUR : compilation de YARA ($A)"; exit 1; }
  done
  mkdir -p "$(dirname "$YARA_BIN")"
  lipo -create "$W/arm64/yara" "$W/x86_64/yara" -output "$YARA_BIN"
  rm -rf "$W"
fi
cp "$YARA_BIN" "$APP/Contents/Helpers/yara"
lipo -info "$APP/Contents/Helpers/yara"
if otool -L "$APP/Contents/Helpers/yara" | tail -n +2 | grep -v -E '^[[:space:]]*(/usr/lib/|/System/)' | grep -v ':$'; then
  echo "ERREUR : le moteur YARA dépend d'une bibliothèque absente des Mac des clients"; exit 1
fi
mkdir -p "$APP/Contents/Resources/rules"
cp Resources/rules/*.yar Resources/rules/LICENCE-elastic.txt "$APP/Contents/Resources/rules/"
cp "$BIN" "$APP/Contents/MacOS/OptiMac"
# Assistant système (installé une seule fois avec le mot de passe, il évite de le redemander ensuite)
mkdir -p "$APP/Contents/Library/LaunchServices"
cp "$(dirname "$BIN")/OptiMacHelper" "$APP/Contents/Library/LaunchServices/com.secureetech.optimac.helper"
cp Resources/com.secureetech.optimac.helper.plist "$APP/Contents/Resources/"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Resources/logo.png "$APP/Contents/Resources/logo.png"
cp -R Resources/Sounds "$APP/Contents/Resources/Sounds"
cp -R Resources/suite "$APP/Contents/Resources/suite"
cp Resources/signatures.json "$APP/Contents/Resources/signatures.json"

# Extension Safari « SecureeTech Protection » (anti-pub, cookies, liens frauduleux, prise en main à distance)
VERSION="$VERSION" BUILD="$BUILD" ./scripts/build-safari-ext.sh "$APP/Contents/PlugIns"

# Agent de démarrage (macOS 13+ via SMAppService) : il doit être dans Contents/Library/LaunchAgents.
mkdir -p "$APP/Contents/Library/LaunchAgents"
cp Resources/LaunchAgent.plist "$APP/Contents/Library/LaunchAgents/com.secureetech.optimac.plist"

# Icône de l'application à partir du logo
ICONSET="dist/AppIcon.iconset"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# macOS 11 n'a pas le moteur async/await de Swift : on l'embarque.
TOOLCHAIN="$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib"
CONC="$(find "$TOOLCHAIN" -path '*swift-5.5/macosx/libswift_Concurrency.dylib' 2>/dev/null | head -1 || true)"
if [ -n "$CONC" ]; then cp "$CONC" "$APP/Contents/Frameworks/"; echo "Concurrency embarqué : $CONC"; else echo "ATTENTION : libswift_Concurrency introuvable"; fi

# Signature : certificat Apple « Developer ID » s'il est fourni (SIGN_IDENTITY), sinon signature ad hoc.
if [ -n "${SIGN_IDENTITY:-}" ]; then
  echo "Signature Developer ID : $SIGN_IDENTITY"
  find "$APP/Contents/Frameworks" -name '*.dylib' -exec codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" {} \;
  codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP/Contents/Helpers/yara"
  codesign --force --timestamp --options runtime --identifier com.secureetech.optimac.helper \
    --sign "$SIGN_IDENTITY" "$APP/Contents/Library/LaunchServices/com.secureetech.optimac.helper"
  codesign --force --timestamp --options runtime --entitlements Resources/SafariExtension.entitlements \
    --sign "$SIGN_IDENTITY" "$APP/Contents/PlugIns/SecureeTech Protection.appex"
  codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP"
  codesign --verify --deep --strict --verbose=2 "$APP"
else
  echo "Pas de certificat : signature ad hoc"
  find "$APP/Contents/Frameworks" -name '*.dylib' -exec codesign --force --sign - {} \;
  codesign --force --sign - "$APP/Contents/Helpers/yara"
  codesign --force --identifier com.secureetech.optimac.helper --sign - "$APP/Contents/Library/LaunchServices/com.secureetech.optimac.helper"
  codesign --force --entitlements Resources/SafariExtension.entitlements --sign - "$APP/Contents/PlugIns/SecureeTech Protection.appex"
  codesign --force --sign - "$APP"
  codesign --verify --verbose "$APP"
fi
lipo -info "$APP/Contents/MacOS/OptiMac"
# Contrôle de compatibilité : version minimale de macOS inscrite dans le programme (attendu : 11.0).
for A in arm64 x86_64; do echo "minos $A : $(vtool -arch $A -show-build "$APP/Contents/MacOS/OptiMac" | awk '/minos/{print $2}')"; done
otool -L "$APP/Contents/MacOS/OptiMac" | grep -i concurrency || true

# Contrôle de la détection : un faux adware (les octets de la règle MaxOfferDeal, sans aucun code) doit être reconnu
# seul, puis à l'intérieur d'un .zip et d'un .dmg. La compilation échoue si OptiMac ne le voit pas.
T="/private/tmp/essai-detection"; rm -rf "$T" && mkdir -p "$T/seul" "$T/zip" "$T/dmg" "$T/sain" "$T/src"
printf '\xcf\xfa\xed\xfe\x07\x00\x00\x01 essai \xBF\xBF\xBF\xE6\xAF\xA7\xA7\xAF\xA4\xAD\xE6\xAB\xA7\xA5\xC8\xAC\xAD\xAE\xA9\xBD\xA4\xBC\x97 fin' > "$T/src/Installer"
chmod +x "$T/src/Installer"
cp "$T/src/Installer" "$T/seul/Installer"
(cd "$T/src" && zip -q "$T/zip/Lecteur video.zip" Installer)
hdiutil create -quiet -volname "Lecteur" -srcfolder "$T/src" -ov -format UDZO "$T/dmg/Lecteur video.dmg"
cp /bin/ls "$T/sain/outil" && printf '#!/bin/sh\necho bonjour\n' > "$T/sain/script.sh"
rm -rf "$T/src"
XP="/Library/Apple/System/Library/CoreServices/XProtect.bundle/Contents/Resources/XProtect.yara"
if [ -f "$XP" ] && "$APP/Contents/Helpers/yara" -w "$XP" "$T/sain/outil" >/dev/null 2>"$T/xprotect.log"; then echo "Règles XProtect d'Apple : lues par le moteur"; else echo "ATTENTION : règles XProtect illisibles sur cette machine"; cat "$T/xprotect.log" 2>/dev/null | head -5; fi
# Application au nom banal cachée dans un dossier invisible (cas rencontré chez un client)
mkdir -p "$T/cache/.screensaver/ScreenSaver.app/Contents/MacOS"
cp /bin/ls "$T/cache/.screensaver/ScreenSaver.app/Contents/MacOS/ScreenSaver"
printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.essai.screensaver</string><key>CFBundleExecutable</key><string>ScreenSaver</string></dict></plist>' > "$T/cache/.screensaver/ScreenSaver.app/Contents/Info.plist"
"$APP/Contents/MacOS/OptiMac" --analyse "$T/cache" | tee "$T/cache.txt"
grep -q "^MENACE.*Application cachée" "$T/cache.txt" || { echo "ERREUR : application cachée non signalée"; exit 1; }
for CAS in seul zip dmg; do
  "$APP/Contents/MacOS/OptiMac" --analyse "$T/$CAS" | tee "$T/$CAS.txt"
  grep -qi "^MENACE.*maxofferdeal" "$T/$CAS.txt" || { echo "ERREUR : adware d'essai non reconnu par son contenu ($CAS)"; exit 1; }
done
"$APP/Contents/MacOS/OptiMac" --analyse "$T/sain" | tee "$T/sain.txt"
if grep -q "^MENACE" "$T/sain.txt"; then echo "ERREUR : fichier sain signalé à tort"; exit 1; fi
echo "Détection : 4 cas reconnus, aucun faux positif"
rm -rf "$T"

# Image disque avec raccourci vers Applications
STAGE="dist/dmg"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "OptiMac" -srcfolder "$STAGE" -ov -format UDZO "dist/OptiMac.dmg"

# Validation par Apple (notarisation) : sans elle, macOS bloque l'ouverture d'un logiciel téléchargé.
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "dist/OptiMac.dmg"
  if [ -n "${NOTARY_KEY:-}" ]; then
    # Clé API App Store Connect « Notarisation Assistance » (équipe ELITE ASSISTANCE SL)
    KEYF="${RUNNER_TEMP:-/tmp}/notary.p8"; printf '%s' "$NOTARY_KEY" > "$KEYF"
    K=(--key "$KEYF" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
    xcrun notarytool submit "dist/OptiMac.dmg" "${K[@]}" --wait --timeout 45m 2>&1 | tee notarisation.log || true
    grep -q "status: Accepted" notarisation.log || {
      ID="$(awk '/^ *id:/{print $2; exit}' notarisation.log)"
      [ -n "$ID" ] && xcrun notarytool log "$ID" "${K[@]}" || true
      rm -f "$KEYF"; echo "ERREUR : validation Apple refusée ou trop longue"; exit 1; }
    rm -f "$KEYF"
    xcrun stapler staple "dist/OptiMac.dmg"
    spctl --assess --type open --context context:primary-signature --verbose=2 "dist/OptiMac.dmg"
  else
    echo "ATTENTION : clé de validation Apple absente, le .dmg est signé mais pas validé (notarisé)"
  fi
fi
# Ancien nom conservé : les liens de téléchargement déjà diffusés continuent de fonctionner.
cp dist/OptiMac.dmg dist/OptiMac-1.0.0.dmg
ls -la dist
