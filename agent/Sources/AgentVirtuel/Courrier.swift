import AppKit

/// Mail d'Apple, Outlook et Thunderbird.
enum Courrier {
    struct Fai { let nom: String, motif: String, imap: String, smtp: String, port: Int, ssl: Bool }
    static let FAI: [Fai] = [("Orange", "orange\\.fr|wanadoo\\.fr", "imap.orange.fr", "smtp.orange.fr", 465), ("Free", "free\\.fr|aliceadsl\\.fr", "imap.free.fr", "smtp.free.fr", 465), ("SFR", "sfr\\.fr|neuf\\.fr|cegetel\\.net|club-internet\\.fr", "imap.sfr.fr", "smtp.sfr.fr", 465), ("Bouygues", "bbox\\.fr", "imap4.bbox.fr", "smtp.bbox.fr", 465), ("La Poste", "laposte\\.net", "imap.laposte.net", "smtp.laposte.net", 465), ("Gmail", "gmail\\.com", "imap.gmail.com", "smtp.gmail.com", 465), ("Outlook.com", "(outlook|hotmail|live|msn)\\.(com|fr)", "outlook.office365.com", "smtp-mail.outlook.com", 587), ("Yahoo", "yahoo\\.(fr|com)|ymail\\.com", "imap.mail.yahoo.com", "smtp.mail.yahoo.com", 465), ("AOL", "aol\\.(com|fr)", "imap.aol.com", "smtp.aol.com", 465), ("Proximus", "proximus\\.be|skynet\\.be", "imap.proximus.be", "relay.proximus.be", 587)].map { Fai(nom: $0.0, motif: "@(\($0.1))$", imap: $0.2, smtp: $0.3, port: $0.4, ssl: true) }
    static func fai(_ mail: String) -> Fai? { FAI.first { a($0.motif, mail.trimmingCharacters(in: .whitespaces)) } }
    static let TB = MAISON + "/Library/Thunderbird"
    static var outlook: String? { appChemin("com.microsoft.Outlook") }
    static var thunderbird: String? { appChemin("org.mozilla.thunderbird") }
    /// Le logiciel que le client utilise : celui qui est ouvert, puis celui du Mac par défaut.
    static func lequel() -> String {
        if !ouverts("com.apple.mail").isEmpty { return "mail" }; if thunderbird != nil, !ouverts("org.mozilla.thunderbird").isEmpty { return "tb" }; if outlook != nil, !ouverts("com.microsoft.Outlook").isEmpty { return "outlook" }
        let d = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "mailto:a@a.fr")!).flatMap { Bundle(url: $0)?.bundleIdentifier } ?? ""
        if d == "org.mozilla.thunderbird", thunderbird != nil { return "tb" }; if d == "com.microsoft.Outlook", outlook != nil { return "outlook" }; return "mail"
    }

    // ── Mail ──
    struct Compte { var nom = "", type = "", serveur = "", port = 0, ssl = false, actif = false, mail = "", smtp = "", sport = 0, sssl = false }
    static let LIRE = """
    tell application "Mail"
      set s to ""
      repeat with c in every account
        set m to ""
        try
          set m to item 1 of (email addresses of c as list)
        end try
        set d to "||0|false"
        try
          set x to delivery account of c
          set d to "|" & (server name of x) & "|" & (port of x) & "|" & (uses ssl of x)
        end try
        set l to ""
        try
          set l to (name of c) & "|" & (account type of c as string) & "|" & (server name of c) & "|" & (port of c) & "|" & (uses ssl of c) & "|" & (enabled of c) & "|" & m & d
        end try
        set s to s & l & linefeed
      end repeat
      return s
    end tell
    """
    /// nil : le client n'a pas donné l'accord, ou Mail ne répond pas.
    static func comptes() -> [Compte]? {
        let r = script(LIRE, 60); if !r.ok { noter("Mail : \(r.err)"); return nil }
        return r.txt.split(separator: "\n").compactMap { l in let p = l.components(separatedBy: "|"); guard p.count >= 10 else { return nil }
            return Compte(nom: p[0], type: p[1], serveur: p[2] == "missing value" ? "" : p[2], port: Int(p[3]) ?? 0, ssl: p[4] == "true", actif: p[5] == "true", mail: p[6], smtp: p[7] == "missing value" ? "" : p[7], sport: Int(p[8]) ?? 0, sssl: p[9] == "true") }
    }
    /// Les comptes ajoutés par la page de connexion (Google, Microsoft, iCloud) se règlent tout seuls : on n'y touche pas.
    static func auto(_ c: Compte) -> Bool { a("icloud|exchange", c.type) || a("(google|gmail|icloud|me\\.com|office365|outlook|yahoo|aol)", c.serveur + c.smtp) && !c.serveur.isEmpty }
    static func juge(_ c: Compte) -> [String] {
        guard let f = fai(c.mail), !auto(c) else { return [] }; var l: [String] = []
        if !c.serveur.isEmpty, a("imap", c.type), c.serveur.lowercased() != f.imap { l.append("reçoit") }
        if !c.smtp.isEmpty, a("smtp|relay|mail", c.smtp), c.smtp.lowercased() != f.smtp || c.sport == 25 { l.append("envoie") }; return l
    }
    static let ACCORD = "Le Mac doit autoriser l'Agent virtuel à utiliser Mail. Ouvrez Confidentialité et sécurité, Automatisation, puis cochez Mail sous Agent virtuel."

    static func lire() -> D {
        let q = lequel(); if q == "tb" { return tbLire() }; if q == "outlook" { return outlLire() }
        var c: [D] = []; let net = internet(); c.append(net ? bon("Internet répond") : ko("Internet ne répond pas", "Sans Internet, aucun mail n'arrive.", rep: "netfond"))
        if ouverts("com.apple.mail").isEmpty, !la(MAISON + "/Library/Mail"), !net { return ["ok": true, "info": ["mail": "mail"], "ctrl": c] }
        guard let l = comptes() else { return ["ok": true, "info": ["mail": "mail"], "ctrl": c + [ko("Je n'ai pas pu regarder Mail", ACCORD, rep: "mailfond", reg: "automatisation")]] }
        if l.isEmpty { return ["ok": true, "info": ["mail": "mail"], "ctrl": c + [ko("Aucune adresse n'est réglée dans Mail", "Ajoutez votre adresse dans les réglages Comptes Internet.", q: "Ajouter une adresse mail dans Mail", reg: "comptes")]] }
        for x in l { if !x.actif { c.append(ko("Le compte \(x.nom) est éteint", "Mail ne regarde plus cette adresse.", rep: "mailfond")); continue }; c.append(bon("Le compte \(x.nom) est allumé"))
            let j = juge(x); for k in j { c.append(ko("Le serveur qui \(k) vos mails est faux", "\(x.nom) utilise \(k == "reçoit" ? x.serveur : "\(x.smtp), port \(x.sport)").", rep: "mailfond")) }
            if net, j.isEmpty, !x.serveur.isEmpty, x.port > 0 { c.append(tcp(x.serveur, x.port, 5) ? bon("Le serveur qui reçoit répond : \(x.serveur)") : ko("Le serveur qui reçoit ne répond pas", "\(x.serveur) est peut-être en panne chez votre fournisseur.", rep: "mailfond")) }
            if net, j.isEmpty, !x.smtp.isEmpty, x.sport > 0 { c.append(tcp(x.smtp, x.sport, 5) ? bon("Le serveur qui envoie répond : \(x.smtp)") : ko("Le serveur qui envoie ne répond pas", "\(x.smtp) refuse ce port, ou il est en panne.", rep: "mailfond")) } }
        let o = script("tell application \"Mail\" to return count of messages of outbox", 20).txt.trimmingCharacters(in: .whitespacesAndNewlines); if let n = Int(o) { c.append(n > 0 ? ko("\(pluriel(n, "mail")) attend\(n > 1 ? "ent" : "") dans la boîte d'envoi", "Souvent, une pièce jointe est trop lourde.", rep: "mailfond", q: "Mes mails restent dans la boîte d'envoi") : bon("Aucun mail n'attend dans la boîte d'envoi")) }
        return ["ok": true, "info": ["mail": "mail"], "ctrl": c]
    }
    static func ech(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
    static func mailReparer() -> D {
        if !internet() { return rep(false, "Internet ne répond pas. Réparez d'abord Internet, puis revenez ici.") }; var f: [String] = []
        guard let l = comptes() else { return rep(false, ACCORD, ["reg": "automatisation"]) }
        if l.isEmpty { return rep(false, "Aucune adresse n'est réglée dans Mail. Ajoutez-la dans la page qui s'ouvre.", ["reg": "comptes"]) }
        for x in l { let n = "account \"\(ech(x.nom))\""
            if !x.actif { if script("tell application \"Mail\" to set enabled of \(n) to true").ok { f.append("J'ai rallumé \(x.nom).") } }
            guard let p = fai(x.mail) else { continue }; let j = juge(x)
            if j.contains("reçoit") { let r = script("tell application \"Mail\"\nset server name of \(n) to \"\(p.imap)\"\nset uses ssl of \(n) to true\nset port of \(n) to 993\nend tell"); if r.ok { f.append("J'ai corrigé le serveur qui reçoit de \(x.nom).") } else { noter("imap : \(r.err)") } }
            if j.contains("envoie") { let r = script("tell application \"Mail\"\nset d to delivery account of \(n)\nset server name of d to \"\(p.smtp)\"\nset uses ssl of d to true\nset port of d to \(p.port)\nset authentication of d to password\nend tell"); if r.ok { f.append("J'ai corrigé le serveur qui envoie de \(x.nom).") } else { noter("smtp : \(r.err)") } } }
        fermer("com.apple.mail", 12, force: true)
        // fichiers temporaires et fenêtres gardées : macOS en refait des neufs. Le dossier des mails n'est jamais touché.
        for p in ["/Library/Caches/com.apple.mail", "/Library/Containers/com.apple.mail/Data/Library/Caches", "/Library/Saved Application State/com.apple.mail.savedState"] { _ = vider(MAISON + p) }
        ouvrir(["-b", "com.apple.mail"]); sleep(6); script("tell application \"Mail\" to check for new mail", 30)
        if ouverts("com.apple.mail").isEmpty { return rep(false, (f + ["Mail ne se rouvre pas. Redémarrez le Mac, puis ouvrez Mail en gardant Majuscule appuyée."]).joined(separator: " "), ["guide": "Mail ne s'ouvre plus", "titre": "Mail ne se rouvre pas"]) }
        let mort = (comptes() ?? []).filter { $0.actif && !$0.serveur.isEmpty && $0.port > 0 && !tcp($0.serveur, $0.port, 5) }.map { $0.serveur }
        if let m = mort.first { return rep(false, (f + ["Mail est remis à neuf, mais le serveur \(m) ne répond pas. La panne vient sans doute de votre fournisseur. Essayez sur son site dans une heure."]).joined(separator: " ")) }
        return rep(true, (f + ["Mail est relancé et regarde vos mails."]).joined(separator: " "))
    }

    // ── Outlook ──
    static func outlLire() -> D {
        var c: [D] = [internet() ? bon("Internet répond") : ko("Internet ne répond pas", "Sans Internet, aucun mail n'arrive.", rep: "netfond")]
        let l = ouverts("com.microsoft.Outlook"); c.append(outlook == nil ? ko("Outlook n'est pas installé", "Il est gratuit dans l'App Store.", q: "Installer Outlook") : bon("Outlook est installé")); if !l.isEmpty { c.append(bon("Outlook est ouvert")) }
        c.append(tcp("outlook.office365.com", 443, 5) ? bon("Les serveurs de Microsoft répondent") : ko("Les serveurs de Microsoft ne répondent pas", "Attendez une heure, ou réparez Internet.", rep: "netfond"))
        let p = pannes("Microsoft Outlook"); c.append(p > 1 ? ko("Outlook a planté \(p) fois en deux semaines", "Ses fichiers temporaires sont sans doute abîmés.", rep: "outlfond") : bon("Outlook ne plante pas")); return ["ok": true, "info": ["mail": "outlook"], "ctrl": c]
    }
    static func outlReparer() -> D {
        guard outlook != nil else { return rep(false, "Outlook n'est pas installé sur ce Mac.", ["guide": "Installer Outlook", "titre": "Outlook manque"]) }
        if !fermer("com.microsoft.Outlook", 15) { return rep(false, "Outlook ne veut pas se fermer. Enregistrez votre mail, fermez Outlook, puis réessayez.") }
        for p in ["/Library/Containers/com.microsoft.Outlook/Data/Library/Caches", "/Library/Caches/com.microsoft.Outlook", "/Library/Saved Application State/com.microsoft.Outlook.savedState", "/Library/Containers/com.microsoft.Outlook/Data/tmp"] { _ = vider(MAISON + p) }
        for x in ["com.microsoft.OutlookMessageAgent", "com.microsoft.outlook.database_daemon", "com.microsoft.OutlookDatabaseUtility"] { fermer(x, 2, force: true) }
        ouvrir(["-b", "com.microsoft.Outlook"]); sleep(8); return ouverts("com.microsoft.Outlook").isEmpty ? rep(false, "Outlook ne se rouvre pas. Réinstallez-le depuis l'App Store : vos mails restent chez votre fournisseur.", ["guide": "Installer Outlook", "titre": "Outlook ne se rouvre pas"]) : rep(true, "Outlook est nettoyé et relancé.")
    }

    // ── Thunderbird ──
    static func tbProfil() -> String? {
        let i = (try? String(contentsOfFile: TB + "/profiles.ini", encoding: .utf8)) ?? ""; var l: [String] = []
        if let d = trouve("\\[Install[^\\]]*\\][^\\[]*?Default=(.+)", i)?[1] { l.append(d) }; if let d = trouve("Path=(.+)\\n(?:[^\\[]*\\n)?Default=1", i)?[1] { l.append(d) }; l += tous("Path=(.+)", i).map { $0[1] }
        for p in l { let c = p.hasPrefix("/") ? p : TB + "/" + p.trimmingCharacters(in: .whitespaces); if la(c + "/prefs.js") { return c } }; return nil
    }
    static func tbPrefs(_ p: String) -> [String: String] { var d: [String: String] = [:]; for m in tous("^user_pref\\(\"([^\"]+)\", (.*)\\);", (try? String(contentsOfFile: p + "/prefs.js", encoding: .utf8)) ?? "") { d[m[1]] = m[2].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }; return d }
    /// Ce qu'il faudrait changer : clé → valeur.
    static func tbJuge(_ d: [String: String]) -> (chg: [String: String], mots: [String]) {
        var c: [String: String] = [:], m: [String] = []
        for k in d.keys where a("^mail\\.identity\\.id\\d+\\.useremail$", k) { let id = String(k.dropLast(10)), mail = d[k] ?? ""; guard let f = fai(mail) else { continue }
            let s = d[id + ".smtpServer"] ?? d["mail.smtp.defaultserver"] ?? "", b = "mail.smtpserver." + s
            if !s.isEmpty, let h = d[b + ".hostname"], h != f.smtp || (Int(d[b + ".port"] ?? "0") ?? 0) != f.port { c[b + ".hostname"] = "\"\(f.smtp)\""; c[b + ".port"] = "\(f.port)"; c[b + ".try_ssl"] = f.port == 465 ? "3" : "2"; m.append("le serveur qui envoie") }
            let n = String(id.dropFirst("mail.identity.".count)); if let cle = d.keys.first(where: { a("^mail\\.account\\.account\\d+\\.identities$", $0) && (d[$0] ?? "").components(separatedBy: ",").contains(n) }), let sv = d[String(cle.dropLast(10)) + "server"] { let e = "mail.server." + sv; if d[e + ".type"] == "imap", let h = d[e + ".hostname"], (d[e + ".realhostname"] ?? h) != f.imap { c[e + ".hostname"] = "\"\(f.imap)\""; c[e + ".realhostname"] = "\"\(f.imap)\""; c[e + ".port"] = "993"; c[e + ".socketType"] = "3"; m.append("le serveur qui reçoit") }
                if a("^mail\\.(outlook|hotmail|live|msn)|outlook", f.imap), d[e + ".authMethod"] != "10", d[e + ".type"] == "imap" { c[e + ".authMethod"] = "10"; if !s.isEmpty { c[b + ".authMethod"] = "10" }; m.append("la connexion moderne de Microsoft") } } }
        return (c, Array(Set(m)).sorted())
    }
    static func tbLire() -> D {
        var c: [D] = [internet() ? bon("Internet répond") : ko("Internet ne répond pas", "Sans Internet, aucun mail n'arrive.", rep: "netfond")]; guard let p = tbProfil() else { return ["ok": true, "info": ["mail": "tb"], "ctrl": c + [ko("Aucune adresse n'est réglée dans Thunderbird", "Ouvrez Thunderbird, menu Outils, Paramètres des comptes.")]] }
        let d = tbPrefs(p), j = tbJuge(d); if d["network.online"] == "false" || d["offline.autoDetect"] == "false" && d["offline.startup_state"] == "3" { c.append(ko("Thunderbird travaille hors connexion", "Il ne regarde plus Internet.", rep: "tbfond")) } else { c.append(bon("Thunderbird est en ligne")) }
        for m in j.mots { c.append(ko("À corriger : \(m)", "Ce réglage ne correspond plus à votre fournisseur.", rep: "tbfond")) }; if j.mots.isEmpty { c.append(bon("Les serveurs sont bien réglés")) }
        for k in d.keys.sorted() where a("^mail\\.(server\\.server\\d+|smtpserver\\.smtp\\d+)\\.hostname$", k) { let h = d[k] ?? "", b = String(k.dropLast(8)); if h == "Local Folders" || a("nobody|feed", h) || h.isEmpty { continue }; let q = Int(d[b + "port"] ?? "") ?? (k.contains("smtp") ? 465 : 993); if j.mots.isEmpty { c.append(tcp(h, q, 5) ? bon("Le serveur répond : \(h)") : ko("Le serveur \(h) ne répond pas", "Il est peut-être en panne chez votre fournisseur.", rep: "tbfond")) } }
        return ["ok": true, "info": ["mail": "tb"], "ctrl": c]
    }
    static func tbReparer() -> D {
        guard let p = tbProfil() else { return rep(false, "Je ne trouve pas vos réglages de Thunderbird. Ouvrez-le une fois, puis réessayez.") }
        if !fermer("org.mozilla.thunderbird", 15) { return rep(false, "Thunderbird ne veut pas se fermer. Enregistrez votre mail, fermez-le, puis réessayez.") }
        var f: [String] = []; let d = tbPrefs(p); var j = tbJuge(d); j.chg["network.online"] = "true"; let fi = p + "/prefs.js"
        if var t = try? String(contentsOfFile: fi, encoding: .utf8) { try? FM.removeItem(atPath: fi + ".agent"); try? FM.copyItem(atPath: fi, toPath: fi + ".agent")
            for (k, v) in j.chg { let l = "user_pref(\"\(k)\", \(v));", m = "(?m)^user_pref\\(\"\(NSRegularExpression.escapedPattern(for: k))\", .*\\);$"; if t.range(of: m, options: .regularExpression) != nil { t = t.replacingOccurrences(of: m, with: NSRegularExpression.escapedTemplate(for: l), options: .regularExpression) } else { t += (t.hasSuffix("\n") ? "" : "\n") + l + "\n" } }
            try? t.write(toFile: fi, atomically: true, encoding: .utf8); if !j.mots.isEmpty { f.append("J'ai corrigé \(j.mots.joined(separator: " et ")).") } }
        for x in ["global-messages-db.sqlite", "panacea.dat", ".parentlock", "startupCache"] { try? FM.removeItem(atPath: p + "/" + x) }
        if thunderbird != nil, ProcessInfo.processInfo.environment["AGENT_ESSAI"] == nil { ouvrir(["-b", "org.mozilla.thunderbird"]); sleep(6); if ouverts("org.mozilla.thunderbird").isEmpty { return rep(false, "Thunderbird ne se rouvre pas. Reprenez-le sur thunderbird.net : vos mails restent sur le Mac.", ["guide": "Installer Thunderbird", "titre": "Thunderbird ne se rouvre pas"]) } }
        return rep(true, (f + ["Thunderbird est nettoyé et relancé. S'il demande votre mot de passe, tapez celui de votre messagerie."]).joined(separator: " "))
    }
    /// Pannes d'un logiciel depuis deux semaines.
    static func pannes(_ nom: String) -> Int { let l = Date().addingTimeInterval(-14 * 86400); var n = 0; for d in [MAISON + "/Library/Logs/DiagnosticReports", MAISON + "/Library/Logs/DiagnosticReports/Retired"] { for f in (try? FM.contentsOfDirectory(atPath: d)) ?? [] where f.hasPrefix(nom) && (f.hasSuffix(".ips") || f.hasSuffix(".crash")) { if let x = (try? FM.attributesOfItem(atPath: d + "/" + f))?[.modificationDate] as? Date, x > l { n += 1 } } }; return n }
}
