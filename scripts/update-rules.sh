#!/bin/bash
# Met à jour les règles de détection publiques livrées avec OptiMac (et téléchargées par les Mac déjà installés) :
# règles Mac et multi-plateformes d'Elastic Security (licence Elastic 2.0, mentions conservées dans chaque règle).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/Resources/rules/elastic.yar"
TMP="$(mktemp -d)"
git clone -q --depth 1 --filter=blob:none --sparse https://github.com/elastic/protections-artifacts "$TMP/src"
git -C "$TMP/src" sparse-checkout set yara/rules >/dev/null
{
  echo "// Règles YARA d'Elastic Security (https://github.com/elastic/protections-artifacts) — Elastic License 2.0."
  echo "// Fichier fabriqué par scripts/update-rules.sh : ne pas le modifier à la main."
  for f in "$TMP"/src/yara/rules/MacOS_*.yar "$TMP"/src/yara/rules/Multi_*.yar; do cat "$f"; echo; done
} > "$TMP/elastic.yar"
# Un fichier qui ne compile pas n'est jamais publié.
if command -v yara >/dev/null; then
  yara -w "$TMP/elastic.yar" "$ROOT/Resources/rules/optimac.yar" "$ROOT/Package.swift" >/dev/null
fi
cp "$TMP/src/LICENSE.txt" "$ROOT/Resources/rules/LICENCE-elastic.txt"
mv "$TMP/elastic.yar" "$OUT"
rm -rf "$TMP"
echo "Règles Elastic : $(grep -c '^rule ' "$OUT")"
