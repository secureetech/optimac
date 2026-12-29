#!/bin/bash
# Fabrique « Agent virtuel.app » (Intel et Apple Silicon, macOS 11 et plus) puis l'image disque.
# ESSAI=1 : ajoute la commande --essai, pour les essais automatiques. Jamais publiée.
set -euo pipefail
cd "$(dirname "$0")/.."; VERSION="$(cat VERSION)"; BUILD="${BUILD:-1}"
(cd ui && node construire.mjs)
OPT=(); [ -n "${ESSAI:-}" ] && OPT=(-Xswiftc -DESSAI)
swift build -c release --arch arm64 --arch x86_64 ${OPT[@]+"${OPT[@]}"}
BIN="$(swift build -c release --arch arm64 --arch x86_64 ${OPT[@]+"${OPT[@]}"} --show-bin-path)/AgentVirtuel"
APP="dist/Agent virtuel.app"; rm -rf dist; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"; cp ui/index.html Resources/bouee.png "$APP/Contents/Resources/"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
I=dist/AppIcon.iconset; mkdir -p $I
for s in 16 32 128 256 512; do sips -z $s $s Resources/icone.png --out $I/icon_${s}x$s.png >/dev/null; sips -z $((s*2)) $((s*2)) Resources/icone.png --out $I/icon_${s}x$s@2x.png >/dev/null; done
iconutil -c icns $I -o "$APP/Contents/Resources/AppIcon.icns"; rm -rf $I
for A in arm64 x86_64; do M="$(vtool -arch $A -show-build "$APP/Contents/MacOS/AgentVirtuel" | awk '/minos/{print $2}')"; echo "$A : macOS $M"; [ "$M" = 11.0 ]; done
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --timestamp --options runtime --entitlements Resources/droits.entitlements --sign "$SIGN_IDENTITY" "$APP"
else codesign --force --options runtime --entitlements Resources/droits.entitlements --sign - "$APP"; fi
codesign --verify --deep --strict --verbose=2 "$APP"
S=dist/dmg; mkdir -p $S; cp -R "$APP" $S/; ln -s /Applications $S/Applications
hdiutil create -quiet -volname "Agent virtuel" -srcfolder $S -ov -format UDZO dist/AgentVirtuel.dmg
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" dist/AgentVirtuel.dmg
  K="${RUNNER_TEMP:-/tmp}/notary.p8"; printf '%s' "$NOTARY_KEY" > "$K"; N=(--key "$K" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
  xcrun notarytool submit dist/AgentVirtuel.dmg "${N[@]}" --wait --timeout 45m 2>&1 | tee notarisation.log || true
  grep -q "status: Accepted" notarisation.log || { ID="$(awk '/^ *id:/{print $2; exit}' notarisation.log)"; [ -n "$ID" ] && xcrun notarytool log "$ID" "${N[@]}" || true; rm -f "$K"; echo "ERREUR : validation Apple refusée"; exit 1; }
  rm -f "$K"; xcrun stapler staple dist/AgentVirtuel.dmg; spctl --assess --type open --context context:primary-signature --verbose=2 dist/AgentVirtuel.dmg
fi
ls -la dist
