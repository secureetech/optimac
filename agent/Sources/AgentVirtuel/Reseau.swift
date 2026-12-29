import Foundation

/// Internet et Wi-Fi.
enum Reseau {
    static let CONNUS = "(google|bing|microsoft|apple|icloud|facebook|youtube|orange\\.fr|free\\.fr|sfr\\.fr|laposte|yahoo|outlook|live\\.com|avast|avg|kaspersky|bitdefender|norton|mcafee|eset|malwarebytes|secureetech|ameli|impots|paypal|amazon|mozilla)"
    static func detourne(_ l: String) -> Bool { !l.trimmingCharacters(in: .whitespaces).hasPrefix("#") && a("^\\s*[0-9a-f:.]+\\s+\\S*" + CONNUS, l) }
    struct Carte { var service = "", nom = "", wifi = false }
    /// Les cartes réseau, dans l'ordre du Mac.
    static func cartes() -> [Carte] { tous("Hardware Port: (.+)\\s*\\n\\s*Device: (en\\d+)", lancer("/usr/sbin/networksetup", ["-listallhardwareports"], 10).txt).map { m in Carte(service: serviceDe(m[2]) ?? m[1], nom: m[2], wifi: a("wi-?fi|airport", m[1])) } }
    static func serviceDe(_ d: String) -> String? { trouve("\\(\\*?\\d*\\*?\\) (.+)\\n\\(Hardware Port: [^,]*, Device: \(d)\\)", lancer("/usr/sbin/networksetup", ["-listnetworkserviceorder"], 10).txt)?[1] }
    static func active() -> (carte: Carte, box: String)? { let r = lancer("/sbin/route", ["-n", "get", "default"], 6).txt; guard let i = trouve("interface: (\\S+)", r)?[1] else { return nil }; return (cartes().first { $0.nom == i } ?? Carte(service: i, nom: i), trouve("gateway: (\\S+)", r)?[1] ?? "") }
    static func adresse(_ c: String) -> String { lancer("/usr/sbin/ipconfig", ["getifaddr", c], 5).txt.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func wifiAllume(_ c: String) -> Bool { !lancer("/usr/sbin/networksetup", ["-getairportpower", c], 6).txt.contains("Off") }
    static func nomResout() -> Bool { !sh("dscacheutil -q host -a name www.apple.com", 8).txt.isEmpty }
    static func boxRepond(_ b: String) -> Bool { b.isEmpty ? false : lancer("/sbin/ping", ["-c", "1", "-t", "3", b], 5).ok || tcp(b, 80, 2) || tcp(b, 443, 2) }
    static func detours() -> Bool { let p = lancer("/usr/sbin/scutil", ["--proxy"], 5).txt; return a("(HTTPEnable|HTTPSEnable|SOCKSEnable|ProxyAutoConfigEnable) : 1", p) }
    static func hostsSale() -> Int { ((try? String(contentsOfFile: "/etc/hosts", encoding: .utf8)) ?? "").components(separatedBy: "\n").filter(detourne).count }
    static func vpn() -> String? { trouve("\\(Connected\\)[^\"]*\"([^\"]+)\"", lancer("/usr/sbin/scutil", ["--nc", "list"], 5).txt)?[1] }

    static func lire() -> D {
        var c: [D] = []; let w = cartes().first { $0.wifi }, net = internet(), act = active()
        if let w { c.append(wifiAllume(w.nom) ? bon("Le Wi-Fi est allumé") : ko("Le Wi-Fi est éteint", "Le Mac ne cherche aucune box.", rep: "netfond")) }
        if let act { let ip = adresse(act.carte.nom); c.append(ip.hasPrefix("169.254") || (ip.isEmpty && act.carte.nom.hasPrefix("en")) ? ko("La box n'a pas donné d'adresse au Mac", "Le Mac est relié, mais il ne peut pas parler à Internet.", rep: "netfond") : bon(act.carte.wifi ? "Le Mac est relié à la box en Wi-Fi" : "Le Mac est relié à la box"))
            if !act.box.isEmpty && !net { c.append(boxRepond(act.box) ? bon("La box répond") : ko("La box ne répond pas", "Débranchez-la dix secondes, rebranchez-la, puis attendez cinq minutes.", rep: "netfond", q: "Les voyants de la box sont rouges")) }
        } else { c.append(ko("Le Mac n'est relié à aucune box", "Choisissez votre Wi-Fi en haut à droite, ou branchez le câble.", rep: "netfond", reg: "wifi")) }
        c.append(net ? bon("Internet répond") : ko("Internet ne répond pas", act == nil ? "C'est normal tant que le Mac n'est pas relié." : "Le Mac et la box se parlent peut-être, mais les sites n'arrivent pas.", rep: "netfond", piece: "net"))
        if act != nil { c.append(nomResout() ? bon("L'annuaire d'Internet marche") : ko("L'annuaire d'Internet ne marche pas", "Les adresses des sites sont introuvables.", rep: "netfond")) }
        c.append(detours() ? ko("Un réglage détourne votre connexion", "Vos pages passent par un autre serveur. C'est rarement voulu chez un particulier.", rep: "netfond") : bon("Aucun détour dans la connexion"))
        let h = hostsSale(); c.append(h > 0 ? ko("\(pluriel(h, "site connu")) détourné\(h > 1 ? "s" : "")", "Un logiciel a changé leur adresse.", rep: "netfond") : bon("Aucun site connu n'est détourné"))
        if let v = vpn() { c.append(ko("Un VPN est allumé : \(v)", "Il peut ralentir ou bloquer des sites. Coupez-le pour essayer.", reg: "vpn")) }
        return ["ok": true, "ctrl": c]
    }
    static func reparer() throws -> D {
        var f: [String] = []; try Aide.root("rien"); let w = cartes().first { $0.wifi }
        for c in cartes() where lancer("/usr/sbin/networksetup", ["-getnetworkserviceenabled", c.service], 5).txt.contains("Disabled") { try Aide.root("serviceon", [c.service]); f.append("J'ai rallumé : \(c.service).") }
        if let w, !wifiAllume(w.nom) { try Aide.root("wifi", [w.nom]); f.append("J'ai rallumé le Wi-Fi.") }
        if detours() { for c in cartes() { try Aide.root("detours", [c.service]) }; f.append("J'ai enlevé un détour.") }
        if hostsSale() > 0 { try Aide.root("hosts"); f.append("J'ai remis la bonne adresse à des sites connus.") }
        try Aide.root("annuaire"); if internet() { return rep(true, (f + ["Internet répond."]).joined(separator: " ")) }
        if let x = active() { try Aide.root("dhcp", [x.carte.nom]); sleep(5) } else if let w { try Aide.root("wifi", [w.nom]) }
        if internet() { return rep(true, (f + ["J'ai redemandé une adresse à la box. Internet répond."]).joined(separator: " ")) }
        if let w, active()?.carte.wifi != false { try Aide.root("wifi", [w.nom]); sleep(6); if internet() { return rep(true, (f + ["J'ai relancé le Wi-Fi. Internet répond."]).joined(separator: " ")) } }
        guard let x = active() else { return rep(false, (f + ["Le Mac est prêt, mais il n'est relié à aucune box. Choisissez votre Wi-Fi en haut à droite, ou branchez le câble, puis réessayez."]).joined(separator: " "), ["reg": "wifi"]) }
        try Aide.root("adresseauto", [x.carte.service]); sleep(4)
        if !nomResout() { try Aide.root("dns", [x.carte.service, "secours"]); sleep(2); if internet() { return rep(true, "L'annuaire de votre box ne marchait plus. J'en ai choisi un autre, gratuit et fiable. Internet répond.") }; try Aide.root("dns", [x.carte.service, "empty"]) }
        if internet() { return rep(true, (f + ["Internet répond."]).joined(separator: " ")) }
        if !boxRepond(x.box) { return rep(false, "Le Mac est réglé, mais votre box ne répond pas. Débranchez-la dix secondes, rebranchez-la, attendez cinq minutes, puis réessayez.", ["piece": "net"]) }
        return rep(false, "Le Mac et la box se parlent, mais Internet n'arrive pas jusqu'à la box. La panne vient de la ligne. Redémarrez la box, puis attendez dix minutes.", ["piece": "net"])
    }
}
