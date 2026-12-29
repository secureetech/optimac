import AppKit

/// Imprimantes : CUPS et AirPrint. On demande son état à l'imprimante elle-même.
enum Imprimante {
    struct Imp { var nom = "", dit = "", uri = "" }
    struct Etat { var papier = false, bourrage = false, capot = false, encre: [String] = [], niveaux: [(String, Int)] = [], autre = "" }
    struct Vue { var nom = "", uri = "", hote = "" }

    static func liste() -> [Imp] {
        tous("^device for ([^:]+): (.+)$", lancer("/usr/bin/lpstat", ["-v"], 10).txt).compactMap { m in
            if a("^(file|cups-pdf|fax|bluetooth):", m[2]) || a("fax", m[1]) { return nil }
            let o = lancer("/usr/bin/lpoptions", ["-p", m[1]], 6).txt; let i = trouve("printer-info='([^']*)'", o)?[1] ?? trouve("printer-info=(\\S+)", o)?[1] ?? m[1]
            return Imp(nom: m[1], dit: i.replacingOccurrences(of: "\\", with: ""), uri: m[2]) }
    }
    static func defautNom() -> String { trouve("destination: (\\S+)", lancer("/usr/bin/lpstat", ["-d"], 6).txt)?[1] ?? "" }
    static func choisie() -> Imp? { let l = liste(), d = defautNom(); return l.first { $0.nom == d } ?? l.first }
    static func arretee(_ n: String) -> Bool { a("^printer \(NSRegularExpression.escapedPattern(for: n)) (disabled|is not accepting)", lancer("/usr/bin/lpstat", ["-p", n], 6).txt) }
    static func attente(_ n: String) -> Int { lancer("/usr/bin/lpstat", ["-o", n], 6).txt.split(separator: "\n").filter { !$0.isEmpty }.count }
    static func hote(_ u: String) -> String? { u.hasPrefix("dnssd:") || u.hasPrefix("usb:") ? nil : trouve("^[a-z]+://(?:[^@/]*@)?\\[?([^/:\\]]+)", u)?[1] }
    static func modele(_ a1: String, _ b: String) -> Bool { let n = Set(tous("\\d{3,5}", a1).map { $0[0] }), t = Set(tous("\\d{3,5}", b).map { $0[0] }); return !n.isDisjoint(with: t) }

    /// Les imprimantes du réseau qui parlent AirPrint. AGENT_IMP : adresse donnée par l'essai automatique.
    static func chercher(_ sec: Int = 5) -> [Vue] {
        var l: [Vue] = []; let s = "/usr/bin/ippfind"
        for t in ["_ipps._tcp", "_ipp._tcp"] { for x in lancer(s, ["-T", "\(sec)", t, "-x", "echo", "{service_name}|{service_hostname}|{service_uri}", ";"], Double(sec) + 6).txt.split(separator: "\n") { let p = x.split(separator: "|", maxSplits: 2).map(String.init); if p.count == 3, !l.contains(where: { $0.nom == p[0] }) { l.append(Vue(nom: p[0], uri: p[2], hote: p[1])) } } }
        if let e = ProcessInfo.processInfo.environment["AGENT_IMP"], let m = trouve("printer-make-and-model[^=]*= (.+)", attributs(e))?[1] { l.insert(Vue(nom: m.trimmingCharacters(in: .whitespaces), uri: e, hote: hote(e) ?? ""), at: 0) }
        return l
    }
    static func surUsb(_ i: Imp) -> Bool { let u = lancer("/usr/sbin/ioreg", ["-p", "IOUSB", "-w0"], 8).txt, n = i.uri.removingPercentEncoding ?? i.uri; if modele(n, u) { return true }; if let s = trouve("serial=([^&]+)", n)?[1], lancer("/usr/sbin/ioreg", ["-p", "IOUSB", "-l", "-w0"], 10).txt.contains(s) { return true }; return false }
    static var vues: [Vue]?
    /// 1 répond, 0 ne répond pas, -1 on ne sait pas.
    static func repond(_ i: Imp) -> Int {
        if i.uri.hasPrefix("usb:") { return surUsb(i) ? 1 : 0 }
        if i.uri.hasPrefix("dnssd:") { let n = (trouve("^dnssd://(.+?)\\._", i.uri)?[1] ?? "").removingPercentEncoding ?? "", v = vues ?? chercher(4); vues = v; return v.contains { $0.nom == n } ? 1 : 0 }
        guard let h = hote(i.uri) else { return -1 }; if let p = trouve("^[a-z]+://[^/]*:(\\d+)", i.uri).flatMap({ Int($0[1]) }) { return tcp(h, p, 3) ? 1 : 0 }; if h == "localhost" || h == "127.0.0.1" { return 1 }
        for p in [631, 9100, 515, 80] where tcp(h, p, 2) { return 1 }; return 0
    }
    static func attributs(_ u: String) -> String { lancer("/usr/bin/ipptool", ["-T", "6", "-tv", u, "get-printer-attributes.test"], 14).txt }
    static func etat(_ i: Imp) -> Etat {
        var u = i.uri; if u.hasPrefix("dnssd:") { let n = (trouve("^dnssd://(.+?)\\._", u)?[1] ?? "").removingPercentEncoding ?? ""; u = (vues ?? chercher(4)).first { $0.nom == n }?.uri ?? "" }
        if !u.hasPrefix("ipp") { u = "ipp://localhost/printers/" + i.nom }
        let t = attributs(u), r = trouve("printer-state-reasons[^=]*= (.+)", t)?[1] ?? ""; var e = Etat()
        e.papier = a("media-(empty|needed)", r); e.bourrage = a("media-jam", r); e.capot = a("(cover|door|interlock)-open", r); if a("output-area-full", r) { e.autre = "le bac de sortie est plein" }
        let n = (trouve("marker-names[^=]*= (.+)", t)?[1] ?? "").components(separatedBy: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"'")) }, l = (trouve("marker-levels[^=]*= (.+)", t)?[1] ?? "").components(separatedBy: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        for (k, v) in l.enumerated() where v >= 0 && v <= 100 { let f = couleur(k < n.count ? n[k] : ""); if !e.niveaux.contains(where: { $0.0 == f }) { e.niveaux.append((f, v)) } }
        if a("(marker-supply|toner|marker-ink)-empty", r) { e.encre = e.niveaux.filter { $0.1 <= 2 }.map { $0.0 }; if e.encre.isEmpty { e.encre = ["encre"] } }
        return e
    }
    static func couleur(_ s: String) -> String { for (m, f) in [("tri-?color|color ink|cmy", "couleurs"), ("black|noir|^k$|bk", "noir"), ("cyan", "bleu"), ("magenta", "rose"), ("yellow", "jaune"), ("waste|maint", "bac d'encre usée")] where a(m, s) { return f }; return s.isEmpty ? "encre" : s.lowercased() }
    /// Le blocage qui vient de l'imprimante, avec les mots du client et le bon guide.
    static func blocage(_ e: Etat) -> (t: String, d: String, q: String)? {
        if e.bourrage { return ("Du papier est coincé dans l'imprimante", "Elle attend qu'on le retire. Je vous montre comment, sans la casser.", "Bourrage papier") }
        if e.capot { return ("Un capot de l'imprimante est ouvert", "Fermez bien tous les capots, jusqu'au clic. Elle repartira toute seule.", "") }
        if e.papier { return ("L'imprimante n'a plus de papier", "Remettez des feuilles dans le bac, puis appuyez sur OK sur l'imprimante. Ce qui attend sortira tout seul.", "L'imprimante ne prend pas le papier") }
        if let x = e.encre.first { return (e.encre.count > 1 ? "Des cartouches sont vides : \(e.encre.joined(separator: ", "))" : x == "encre" ? "Une cartouche est vide" : "La cartouche \(x) est vide", "Beaucoup d'imprimantes refusent d'imprimer avec une cartouche vide, même en noir.", "Changer une cartouche d'encre") }
        if !e.autre.isEmpty { return ("L'imprimante est bloquée : \(e.autre)", "Réglez ce point sur l'imprimante. Elle repartira toute seule.", "") }
        return nil
    }
    static func niveaux(_ e: Etat) -> String { e.niveaux.map { "\($0.0) \($0.1) %" }.joined(separator: ", ") }

    static func lire() -> D {
        var c: [D] = []; vues = nil
        c.append(lancer("/usr/bin/lpstat", ["-r"], 6).txt.contains("is running") ? bon("Le service d'impression marche") : ko("Le service d'impression est arrêté", "Le Mac ne peut rien envoyer à l'imprimante.", rep: "impfond"))
        guard let i = choisie() else { return ["ok": true, "info": ["imp": 0], "ctrl": c + [ko("Aucune imprimante n'est installée", "Je peux la chercher et l'installer. Allumez-la avant.", rep: "impajout")]] }
        c.append(bon("\(i.dit) est installée"))
        let n = attente(i.nom); if arretee(i.nom) { c.append(ko("L'imprimante est en pause", "Le Mac garde vos documents au lieu de les envoyer.", rep: "impfond")) } else { c.append(bon("L'imprimante n'est pas en pause")) }
        c.append(n > 0 ? ko(n > 1 ? "\(n) impressions sont bloquées" : "Une impression est bloquée", "Elle\(n > 1 ? "s empêchent" : " empêche") les autres de sortir.", rep: "impfond") : bon("Aucune impression n'est bloquée"))
        let r = repond(i); if r == 1 { c.append(bon("L'imprimante répond au Mac")) } else if r == 0 {
            let v = i.uri.hasPrefix("usb:") ? nil : (vues ?? chercher(4)).first { modele($0.nom, i.dit + i.nom) }
            c.append(v != nil ? ko("L'imprimante a changé d'adresse", "La box lui a donné un nouveau numéro. Le Mac la cherche au mauvais endroit.", rep: "impfond") : ko("L'imprimante ne répond pas", i.uri.hasPrefix("usb:") ? "Vérifiez qu'elle est allumée et que le câble est bien enfoncé." : "Vérifiez qu'elle est allumée et reliée à la même box que le Mac.", rep: "impfond", q: i.uri.hasPrefix("usb:") ? "" : "Reconnecter l'imprimante au Wi-Fi", piece: "imp")) }
        if r != 0 { let e = etat(i); if let b = blocage(e) { c.append(ko(b.t, b.d, q: b.q)) } else { c.append(bon(e.niveaux.isEmpty ? "L'imprimante ne signale rien" : "Papier et capot : tout va bien. Encre : " + niveaux(e))) } }
        let o = lancer("/usr/bin/lpoptions", ["-p", i.nom, "-l"], 8).txt; if let p = trouve("^(PageSize|media)[^:]*: .*?\\*(\\S+)", o)?[2] { c.append(a("letter", p) ? ko("Le papier est réglé en format américain", "Vos pages peuvent être coupées ou refusées.", rep: "impfond") : bon("Le papier est réglé en A4")) }
        return ["ok": true, "info": ["imp": 1, "impNom": i.dit], "ctrl": c]
    }
    static func pageTest() -> String {
        let f = NSTemporaryDirectory() + "page de test.pdf"; var r = CGRect(x: 0, y: 0, width: 595, height: 842); guard let c = CGContext(URL(fileURLWithPath: f) as CFURL, mediaBox: &r, nil) else { return "" }
        c.beginPDFPage(nil); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        ("Page de test" as NSString).draw(at: NSPoint(x: 60, y: 740), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 30)])
        ("Si vous lisez cette page, votre imprimante marche.\n\nAgent virtuel SecureeTech" as NSString).draw(in: NSRect(x: 60, y: 600, width: 460, height: 110), withAttributes: [.font: NSFont.systemFont(ofSize: 17)])
        for (k, x) in [NSColor.cyan, .magenta, .yellow, .black].enumerated() { x.setFill(); NSRect(x: 60 + k * 70, y: 520, width: 56, height: 40).fill() }
        NSGraphicsContext.restoreGraphicsState(); c.endPDFPage(); c.closePDF(); return f
    }
    /// Page de test, suivie jusqu'au bout.
    static func essai(_ n: String, _ sec: Double = 60) -> (Bool, String) {
        let r = lancer("/usr/bin/lp", ["-d", n, "-o", "media=A4", pageTest()], 20); guard let id = trouve("request id is (\\S+)", r.txt)?[1] else { noter("lp : \(r.err)"); return (false, "Le Mac refuse d'envoyer la page de test.") }
        let h = Date(); while Date().timeIntervalSince(h) < sec { sleep(2)
            if !lancer("/usr/bin/lpstat", ["-o", n], 6).txt.contains(id + " ") { return (true, "La page de test est partie. Regardez si elle sort.") }
            if arretee(n) { let t = lancer("/usr/bin/lpstat", ["-p", n], 6).txt; noter("test : \(t)"); lancer("/usr/bin/cancel", [id], 6); return (false, a("filter", t) ? "Le logiciel de l'imprimante est abîmé." : "La page de test est restée bloquée.") } }
        lancer("/usr/bin/cancel", [id], 6); return (false, "La page de test ne part pas.")
    }
    static func reparer() throws -> D {
        guard var i = choisie() else { return try installer() }; vues = nil; var f = ["J'ai vidé ce qui était bloqué et relancé l'impression."]
        let c = try Aide.root("cups"); if !c.txt.contains("is running") { return rep(false, "Le service d'impression refuse de démarrer. Redémarrez le Mac, puis relancez cette réparation.") }
        try Aide.root("impmarche", [i.nom])
        if repond(i) == 0 {
            if i.uri.hasPrefix("usb:") { return rep(false, "Le Mac ne voit pas votre \(i.dit) sur le câble. Elle est éteinte, ou le câble passe mal. Vérifions ensemble si c'est le câble.", ["piece": "imp"]) }
            guard let v = (vues ?? chercher(8)).first(where: { modele($0.nom, i.dit + i.nom) }) else { return rep(false, "Le Mac est prêt, mais votre \(i.dit) ne répond pas sur la box. Éteignez-la, attendez dix secondes, rallumez-la, attendez deux minutes, puis réessayez.", ["guide": "Reconnecter l'imprimante au Wi-Fi", "titre": "L'imprimante ne répond pas"]) }
            if try Aide.root("impadresse", [i.nom, v.uri]).ok { f.append("J'ai retrouvé son adresse sur le Wi-Fi."); i.uri = v.uri; try Aide.root("impmarche", [i.nom]) } }
        if let b = blocage(etat(i)) { return rep(false, "\(b.t). \(b.d)", ["guide": b.q, "titre": "C'est l'imprimante qui attend"]) }
        if a("^(PageSize|media)[^:]*: .*\\*(Letter|na_letter)", lancer("/usr/bin/lpoptions", ["-p", i.nom, "-l"], 8).txt) { try Aide.root("impa4", [i.nom]); f.append("J'ai réglé le papier sur A4.") }
        if defautNom() != i.nom { lancer("/usr/bin/lpoptions", ["-d", i.nom], 6) }
        var t = essai(i.nom)
        if !t.0, let v = (vues ?? chercher(8)).first(where: { modele($0.nom, i.dit + i.nom) }), let n = try ajouter(v) { let t2 = essai(n); if t2.0 { f.append("Son ancien logiciel était abîmé : je l'ai ajoutée avec AirPrint."); lancer("/usr/bin/lpoptions", ["-d", n], 6); t = t2 } else { try Aide.root("impretire", [n]) } }
        return t.0 ? rep(true, (f + [t.1]).joined(separator: " ")) : rep(false, (f + [t.1, "Le Mac est remis à neuf : il reste à vérifier l'imprimante elle-même."]).joined(separator: " "), ["piece": "imp"])
    }
    static func ajouter(_ v: Vue) throws -> String? {
        var n = v.nom.folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "[^A-Za-z0-9]+", with: "_", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: "_")); if n.isEmpty { n = "Imprimante" }; n = String(n.prefix(60))
        let b = n; var k = 2; let l = liste().map { $0.nom }; while l.contains(n) { n = "\(b)_\(k)"; k += 1 }
        let r = try Aide.root("impajout", [n, v.uri, v.nom.replacingOccurrences(of: "\n", with: " ")]); if !r.ok { noter("ajout \(v.uri) : \(r.err) \(r.txt)") }
        guard r.ok, liste().contains(where: { $0.nom == n }) else { return nil }; try Aide.root("impmarche", [n]); try Aide.root("impa4", [n]); return n
    }
    static func installer() throws -> D {
        try Aide.root("rien"); if !lancer("/usr/bin/lpstat", ["-r"], 6).txt.contains("is running") { try Aide.root("cups") }; let deja = liste(), v = chercher(8).filter { x in !deja.contains { modele($0.dit + $0.nom, x.nom) } }
        for x in v { if let n = try ajouter(x) { lancer("/usr/bin/lpoptions", ["-d", n], 6); let t = essai(n); return t.0 ? rep(true, "J'ai trouvé et installé : \(x.nom). \(t.1)", ["info": ["imp": 1]]) : rep(false, "J'ai installé \(x.nom), mais \(t.1.prefix(1).lowercased() + t.1.dropFirst())", ["piece": "imp", "info": ["imp": 1]]) } }
        let u = try Aide.root("impusb").txt; if let m = trouve("uri = (usb://\\S+)[\\s\\S]*?make-and-model = (.+)", u) { return rep(false, "Le Mac voit \(m[2]) sur le câble. Dans la page qui s'ouvre, cliquez sur Ajouter, choisissez-la, puis Ajouter encore.", ["reg": "imprimantes", "guide": "Installer une imprimante sur le Mac", "titre": "Il reste un clic"]) }
        if let d = deja.first { return rep(false, "Votre \(d.dit) est déjà installée, et je n'en trouve pas d'autre. Si elle n'imprime pas, lancez la réparation complète.") }
        return rep(false, "Je ne trouve pas d'imprimante, ni sur le câble, ni sur la box. Allumez-la, reliez-la au même Wi-Fi que le Mac, attendez deux minutes, puis réessayez.", ["guide": "Reconnecter l'imprimante au Wi-Fi", "titre": "L'imprimante ne se montre pas"])
    }
    static func montrer() -> D {
        guard let i = choisie() else { return rep(true, "Aucune imprimante n'est installée.", ["titre": "Pas d'imprimante", "boutons": [["t": "L'installer", "act": "impajout"]]]) }; vues = nil
        if repond(i) == 0 { return rep(true, "Votre \(i.dit) ne répond pas. Vérifiez qu'elle est allumée.", ["titre": "L'imprimante ne répond pas", "boutons": [["t": "Réparer l'imprimante", "act": "impfond"]]]) }
        let e = etat(i), b = blocage(e); return rep(true, b.map { "\($0.t). \($0.d)" } ?? (e.niveaux.isEmpty ? "Tout va bien, mais cette imprimante ne donne pas son niveau d'encre." : "Papier et capot : tout va bien."), ["titre": i.dit, "table": e.niveaux.map { ["Encre \($0.0)", "\($0.1) %"] }, "boutons": b.flatMap { $0.q.isEmpty ? nil : [["t": "Me montrer comment", "f": $0.q]] } ?? []])
    }
    /// Pour le test « pièce ou câble ».
    static func indices() -> D {
        var d: D = ["ok": true, "lien": "", "scan": 0, "portable": PORTABLE ? 1 : 0, "dit": ""]; guard let i = choisie() else { return d }; vues = nil; let u = i.uri.hasPrefix("usb:"); d["lien"] = u ? "usb" : "reseau"; let r = repond(i)
        d["dit"] = r == 1 ? (u ? "Le Mac voit votre imprimante sur le câble." : "Votre imprimante répond sur la box.") : r == 0 ? (u ? "Le Mac ne voit pas votre imprimante sur le câble." : "Votre imprimante ne répond pas sur la box.") : ""; return d
    }
}
