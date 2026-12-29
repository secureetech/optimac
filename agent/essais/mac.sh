#!/bin/bash
# Essais sur un vrai Mac. Usage : essais/mac.sh "dist/Agent virtuel.app"
B="$(cd "$1" && pwd)/Contents/MacOS/AgentVirtuel"; export AGENT_SUDO=1 AGENT_ESSAI=1; R=0; T=/tmp/essai; rm -rf $T; mkdir -p $T
A(){ "$B" --essai "$@" 2>>$T/err.txt; }
V(){ if grep -qE "$2" <<<"$3"; then echo "  BON : $1"; else echo "  RATÉ : $1 : ${3:0:700}"; R=1; fi; }
echo "== contrôles"; for g in imp mail net nav son mic blue clav souris ecran usb lent place disque maj word app tm batt secu bureau pdf; do s=$(date +%s); o="$(A lire $g)"; echo "$g ($(( $(date +%s)-s )) s) ${o:0:900}"; V "lecture $g" '"ok":true' "$o"; done
echo "== montrer"; for k in occupe pannes fichemac gros batterie disque adware distance wordrecup impetat; do o="$(A act $k)"; echo "$k ${o:0:500}"; V "$k" '"ok":true' "$o"; done
echo "== imprimante"; mkdir -p $T/spool; which ippeveprinter ippfind ipptool; ippeveprinter -h >/dev/null 2>&1; 
ippeveprinter -d $T/spool -k -M HP -m "DeskJet 2710 series" -p 8631 -f application/pdf,image/urf,image/pwg-raster "HP DeskJet 2710 series" >$T/ipp.txt 2>&1 & P=$!; sleep 5; ippfind -T 5
o="$(A act impajout)"; echo "$o"; V "imprimante trouvée et installée" '"ok":true' "$o"; lpstat -v; ls -la $T/spool; V "la page de test est arrivée" 'pdf|urf|pwg|ras' "$(ls $T/spool)"
o="$(A lire imp)"; echo "$o"; V "elle répond" "répond au Mac" "$o"; N="$(lpstat -d | sed 's/.*: //')"
sudo cupsdisable "$N"; echo essai | lp -d "$N" >/dev/null; o="$(A lire imp)"; V "pause et file vues" "en pause.*bloquée" "$o"; o="$(A act impfond)"; echo "$o"; V "réparation complète" '"ok":true' "$o"; V "plus en pause" "idle|enabled" "$(lpstat -p "$N")"
sudo lpadmin -p "$N" -v ipp://192.0.2.9:631/ipp/print; o="$(A lire imp)"; V "mauvaise adresse vue" "changé d'adresse" "$o"; o="$(A act impfond)"; echo "$o"; V "adresse retrouvée" "retrouvé son adresse" "$o"
kill $P; sleep 2; o="$(A act impfond)"; echo "$o"; V "éteinte : le dit" "ne répond pas" "$o"; sudo lpadmin -x "$N"
echo "== réparations"; ls ~/Library/LaunchAgents; mkdir -p ~/Library/LaunchAgents; printf '<?xml version="1.0"?><plist version="1.0"><dict><key>Label</key><string>fr.essai.lent</string><key>ProgramArguments</key><array><string>/bin/sleep</string><string>9</string></array></dict></plist>' > ~/Library/LaunchAgents/fr.essai.lent.plist; for k in netfond sonfond micfond clavfr clavfond sourisfond defile clair accel remets place corbeille majfond bureau heure spotlight file storefond icloudfond officefond navfond rosetta bluefond ecranfond usbfond; do s=$(date +%s); o="$(A act $k)"; echo "$k ($(( $(date +%s)-s )) s) ${o:0:500}"; V "$k répond" '"dit":"[^"]' "$o"; done
for k in netfond accel place clavfr heure bureau file; do o="$(A act $k)"; V "$k réussit" '"ok":true' "$o"; done
A act remets; V "démarrage coupé puis remis" "fr.essai.lent" "$(ls ~/Library/LaunchAgents)"
echo "== détour et sites détournés"; S="$(networksetup -listallnetworkservices | sed -n 2p)"; sudo networksetup -setwebproxy "$S" 127.0.0.1 9; echo "1.2.3.4 www.google.com" | sudo tee -a /etc/hosts >/dev/null; o="$(A lire net)"; echo "$o"; V "vus" "détourne votre.*détourné" "$o"; o="$(A act netfond)"; echo "$o"; V "enlevés" '"ok":true' "$o"; V "hosts propre" "^0$" "$(grep -c google /etc/hosts)"
echo "== disque branché"; hdiutil create -quiet -size 40m -fs ExFAT -volname CLE $T/c.dmg; D="$(hdiutil attach -nomount $T/c.dmg | awk '/exfat|Windows_NTFS|EXFAT|Microsoft/{print $1}' | tail -1)"; o="$(A lire usb)"; echo "$D $o"; V "clé vue, pas ouverte" "CLE » est branché" "$o"; o="$(A act usbfond)"; echo "$o"; V "clé ouverte" "ouvert « CLE »" "$o"; V "clé seule dans la liste" "CLE » est ouvert" "$(A lire usb)"
echo "== fichiers"; cd $T; echo bonjour > a.txt; seq 1 40000 > b.txt; zip -q z.zip a.txt b.txt; tar --format 7zip -cf s.7z a.txt b.txt; head -c 60000 z.zip > coupe.zip; cp z.zip faux.pdf; printf '<!DOCTYPE html><html>x</html>' > page.pdf; printf 'MZ\x90' > facture.pdf.exe; cp facture.pdf.exe cv.pdf; : > vide.docx; cupsfilter a.txt > p.pdf 2>/dev/null; head -c 700 p.pdf > pcoupe.pdf; textutil -convert docx a.txt -output t.docx
for x in "z.zip|bon état" "s.7z|sais l'ouvrir" "coupe.zip|abîmé" "faux.pdf|mauvais nom" "page.pdf|pas le bon fichier" "cv.pdf|programme" "vide.docx|vide" "p.pdf|bon état" "pcoupe.pdf|abîmé" "t.docx|bon état"; do f="${x%%|*}"; o="$(A act fichier "{\"f\":\"$T/$f\"}")"; V "$f" "${x#*|}" "$o"; done
for x in "z.zip|extraire|2 fichiers" "s.7z|extraire|2 fichiers" "coupe.zip|extraire|fichier" "faux.pdf|nom|s'appelle maintenant" "p.pdf|pdf|copie propre" "t.docx|texte|sauvé"; do IFS='|' read -r f k m <<<"$x"; o="$(A act fichierok "{\"f\":\"$T/$f\",\"fix\":\"$k\"}")"; V "$f $k" "$m" "$o"; done; ls $T
mkdir -p "$HOME/Verrou"; echo x > "$HOME/Verrou/f"; sudo chown -R root "$HOME/Verrou"; sudo chmod -R 700 "$HOME/Verrou"; V "droits rendus" '"ok":true' "$(A act droits "{\"f\":\"$HOME/Verrou\"}")"; V "système refusé" "n'y touche pas" "$(A act droits '{"f":"/usr/local"}')"; V "sortie par un lien refusée" "n'y touche pas" "$(ln -s /etc "$HOME/lien"; A act droits "{\"f\":\"$HOME/lien\"}")"
echo "== Thunderbird"; P="$HOME/Library/Thunderbird/Profiles/x.default"; mkdir -p "$P"; printf '[Profile0]\nName=default\nIsRelative=1\nPath=Profiles/x.default\nDefault=1\n' > "$HOME/Library/Thunderbird/profiles.ini"
cat > "$P/prefs.js" <<'X'
user_pref("mail.account.account1.identities", "id1");
user_pref("mail.account.account1.server", "server1");
user_pref("mail.identity.id1.smtpServer", "smtp1");
user_pref("mail.identity.id1.useremail", "marie@orange.fr");
user_pref("mail.server.server1.hostname", "imap.faux.fr");
user_pref("mail.server.server1.type", "imap");
user_pref("mail.server.server1.port", 143);
user_pref("mail.smtpserver.smtp1.hostname", "smtp.orange.fr");
user_pref("mail.smtpserver.smtp1.port", 25);
X
o="$(A act tbfond)"; echo "$o"; cat "$P/prefs.js"; V "serveurs corrigés" 'server1.hostname", "imap.orange.fr"' "$(cat "$P/prefs.js")"; V "port corrigé" 'smtp1.port", 465' "$(cat "$P/prefs.js")"
echo "== intrus"; L="$HOME/Library/LaunchAgents"; mkdir -p "$L"; cat > "$L/com.searchmarquis.agent.plist" <<X
<?xml version="1.0"?><plist version="1.0"><dict><key>Label</key><string>com.searchmarquis.agent</string><key>ProgramArguments</key><array><string>/tmp/.x/run</string></array></dict></plist>
X
sudo cp "$L/com.searchmarquis.agent.plist" /Library/LaunchDaemons/com.genieo.engine.plist; o="$(A act adware)"; echo "$o"; V "intrus vus" "suspect" "$o"; o="$(A act adwareok)"; echo "$o"; V "intrus de côté" '"ok":true' "$o"; V "il n'en reste pas" "Aucun intrus" "$(A act adware)"
echo "== logiciels"; o="$(A apps app)"; echo "${o:0:400}"; cp -R /System/Applications/Chess.app /Applications/Essai.app 2>/dev/null; /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.essai.jeu" /Applications/Essai.app/Contents/Info.plist; mkdir -p ~/Library/Caches/com.essai.jeu; o="$(A act desin '{"f":"/Applications/Essai.app","nom":"Essai"}')"; echo "$o"; V "désinstallé" '"ok":true' "$o"; V "système protégé" "fait partie de macOS" "$(A act desin '{"f":"/System/Applications/Mail.app","nom":"Mail"}')"; V "pas installé : le dit" "n'est pas installé" "$(A act pdffond)"; V "pdf par défaut" '"dit"' "$(A act pdfdef)"
echo "== mot de passe du Mac"; sudo sysadminctl -addUser essai -password Essai-9317 -admin 2>&1 | tail -1; o="$(env -u AGENT_SUDO AGENT_COMPTE=Essai-9317 "$B" --essai act heure)"; echo "$o"; V "accord donné : réparé" '"ok":true' "$o"; o="$(env -u AGENT_SUDO AGENT_COMPTE=mauvais "$B" --essai act heure)"; echo "$o"; V "accord refusé : rien changé" '"refus":true' "$o"; sleep 2; V "l'aide s'arrête avec la fenêtre" "^$" "$(pgrep -f -- --aide)"
echo "== licence"; o="$(A licence)"; echo "$o"; V "offre" '"offre":true' "$o"; V "clé fausse refusée" "existe pas|bonne forme" "$(A licence activer '{"cle":"SA-AAAA-AAAA-AAAA"}')"; V "sans clé : refus" 'demande une cl' "$(A verrou place)"; o="$(A maj)"; echo "$o"
echo "== geste inconnu"; [ -s $T/err.txt ] && head -20 $T/err.txt; echo "== journal"; tail -40 "$HOME/Library/Application Support/SecureeTech Agent/journal.txt"
[ $R = 0 ] && echo "TOUT EST BON" || echo "DES ESSAIS ONT ÉCHOUÉ"; exit $R
