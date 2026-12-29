import AppKit

// --aide : la partie administrateur, lancée par la fenêtre après l'accord du client.
let ARGS = CommandLine.arguments
if ARGS.count == 4, ARGS[1] == "--aide", let u = uid_t(ARGS[2]), let p = pid_t(ARGS[3]) { Aide.servir(u, p) }
#if ESSAI
// --essai quoi id json : une demande au moteur, sans fenêtre (compilation d'essai seulement).
if ARGS.count >= 3, ARGS[1] == "--essai" {
    let q = ARGS[2], i = ARGS.count > 3 ? ARGS[3] : "", p = ARGS.count > 4 ? ((try? JSONSerialization.jsonObject(with: Data(ARGS[4].utf8))) as? D ?? [:]) : [:]
    let r: D; if q == "act", let f = Moteur.ACT[i] { do { r = try f(p) } catch { r = rep(false, "pas d'accord", ["refus": true]) } } else if q == "verrou" { r = Moteur.appeler("act", i, p) } else if q == "type" { r = ["ok": true, "type": Fichiers.type(i)] } else { r = Moteur.appeler(q, i, p) }
    print(json(r)); exit(0)
}
#endif
let appli = NSApplication.shared, delegue = Appli()
appli.delegate = delegue
withExtendedLifetime(delegue) { appli.run() }
