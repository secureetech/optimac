import AppKit
import Security

/// Clé SA, vérifiée par le serveur SecureeTech. Le jeton reçu est signé : il est contrôlé ici, même sans Internet.
enum Licence {
    static let API = "https://api.secureetech.com", F = DOSSIER + "/licence.json", OF = DOSSIER + "/offerte.txt"
    static let CLE = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAwKIywxBtJ/gluJ5G/5B1s31wXjH9E9GlJlYv62M3QbFZ7P1WX0smHRfk9EyXjKC7pooYRySKSjaKNBjYWXsNPP9CCshJLQcRIqbiwqg/ZVQg2kXvi6xKlnu3Dm7wzKzUeQvtaALQT2X9V7Hb9hVN43p768ZxSjImRwmbXU6NjEo55OAS1wx/bVhLiBDsAIQSHuGjftCRDnip6SZAn56aFxciF4eACet/SF0Bae44XGg8LWBVxW1e8HkqMenBQqNMEtp2vu4V4Rpvoo6odHrQU8txe7szx7FMH7t0jvpA7ZgUtuhTDDV+Wy15bCrQO2LXjoKS3fHUiCj5OZQcf0J+vQIDAQAB"
    static func b64(_ s: String) -> Data? { var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/"); while t.count % 4 != 0 { t += "=" }; return Data(base64Encoded: t) }
    static let cle: SecKey? = { guard let d = Data(base64Encoded: CLE) else { return nil }; let q: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPublic]; return SecKeyCreateWithData(d as CFData, q as CFDictionary, nil) ?? SecKeyCreateWithData(d.dropFirst(24) as CFData, q as CFDictionary, nil) }()
    /// Date de fin si le jeton est bon, pour ce Mac et pour ce logiciel.
    static func fin(_ j: String) -> Date? {
        let p = j.split(separator: ".").map(String.init); guard p.count == 2, let s = b64(p[1]), let c = b64(p[0]), let k = cle, SecKeyVerifySignature(k, .rsaSignatureMessagePKCS1v15SHA256, Data(p[0].utf8) as CFData, s as CFData, nil), let d = try? JSONSerialization.jsonObject(with: c) as? D, d["mid"] as? String == MACHINE, let e = (d["exp"] as? NSNumber)?.doubleValue else { return nil }
        if let x = d["product"] as? String ?? d["prod"] as? String, !["agent", "all"].contains(x) { return nil }; let f = Date(timeIntervalSince1970: e); return f > Date() ? f : nil
    }
    static func lireF() -> D { FM.contents(atPath: F).flatMap { try? JSONSerialization.jsonObject(with: $0) as? D } ?? [:] }
    static func garder(_ j: String, _ f: String) { try? json(["token": j, "fin": f, "vu": Date().timeIntervalSince1970]).write(toFile: F, atomically: true, encoding: .utf8) }
    static func active() -> Bool { (lireF()["token"] as? String).flatMap(fin) != nil }
    static func offre() -> String { (try? String(contentsOfFile: OF, encoding: .utf8)) ?? "" }
    /// Une clé, ou la réparation offerte prise depuis moins de quatre heures.
    static func permis() -> Bool {
        if active() { return true }; let o = offre(); guard o.hasPrefix("cours "), let h = Double(o.dropFirst(6)) else { return false }
        let d = Date().timeIntervalSince1970 - h; return d >= -60 && d < 14400
    }
    static func poster(_ c: String, _ b: D) -> (Int, D) {
        var r = URLRequest(url: URL(string: API + c)!, timeoutInterval: 15); r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.setValue("AgentVirtuelMac/" + version(), forHTTPHeaderField: "User-Agent"); r.httpBody = try? JSONSerialization.data(withJSONObject: b)
        let s = DispatchSemaphore(value: 0); var o: (Int, D) = (0, [:]); URLSession.shared.dataTask(with: r) { d, x, _ in o = ((x as? HTTPURLResponse)?.statusCode ?? 0, d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? D } ?? [:]); s.signal() }.resume(); _ = s.wait(timeout: .now() + 20); return o
    }
    static func jour(_ s: String) -> String { guard let m = trouve("^(\\d{4})-(\\d{2})-(\\d{2})", s) else { return "" }; return "\(m[3])/\(m[2])/\(m[1])" }
    static func etat() -> D {
        var d = lireF(); if let j = d["token"] as? String { let v = d["vu"] as? Double ?? 0; if fin(j) == nil || Date().timeIntervalSince1970 - v > 3 * 86400 { let r = poster("/v1/agent/heartbeat", ["token": j]); if r.0 == 200, let n = r.1["token"] as? String, fin(n) != nil { garder(n, d["fin"] as? String ?? ""); d = lireF() } else if r.0 == 403 || r.0 == 400 { try? FM.removeItem(atPath: F); d = [:] } } }
        let a1 = (d["token"] as? String).flatMap(fin) != nil; return ["ok": true, "pro": a1, "fin": jour(d["fin"] as? String ?? ""), "offre": !a1 && !offre().hasPrefix("finie"), "prix": prix]
    }
    static let prix: String = { let r = web(API + "/v1/prix", 6); if r.0 == 200, let d = try? JSONSerialization.jsonObject(with: Data(r.1.utf8)) as? D, let x = ((d["produits"] as? D)?["agent"] as? D)?["prix"] as? String { return x }; return "49,90 €" }()
    static func repondre(_ id: String, _ p: D) -> D {
        switch id {
        case "activer":
            let r = poster("/v1/agent/activate", ["key": (p["cle"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines), "machine_id": MACHINE, "hostname": Host.current().localizedName ?? "Mac", "os": "macOS \(VERSION_MAC.majorVersion).\(VERSION_MAC.minorVersion)", "app_version": "Mac " + version()])
            if r.0 == 200, let j = r.1["token"] as? String, fin(j) != nil { garder(j, r.1["current_period_end"] as? String ?? ""); return etat() }; return rep(false, r.0 == 0 ? "Je n'arrive pas à joindre SecureeTech. Vérifiez Internet, puis réessayez." : (r.1["message"] as? String ?? "Cette clé est refusée. Vérifiez-la, ou écrivez à support@secureetech.com."))
        case "offerte": if offre().hasPrefix("finie") { return rep(false, "Votre réparation offerte a déjà servi.") }; let r = poster("/v1/agent/offerte", ["machine_id": MACHINE]); if r.0 == 0 { return rep(false, "Il faut Internet pour cette réparation offerte. Si Internet est en panne, suivez le guide gratuit.") }; if r.1["deja"] as? Bool == true { try? "finie".write(toFile: OF, atomically: true, encoding: .utf8); return rep(false, "Votre réparation offerte a déjà servi.") }; try? "cours \(Date().timeIntervalSince1970)".write(toFile: OF, atomically: true, encoding: .utf8); return rep(true)
        case "finie": if offre().hasPrefix("cours") { try? "finie".write(toFile: OF, atomically: true, encoding: .utf8); _ = poster("/v1/agent/offerte", ["machine_id": MACHINE, "fin": true]) }; return rep(true)
        default: return etat() }
    }
}

/// Nouvelle version : téléchargée chez SecureeTech, contrôlée (signature ELITE ASSISTANCE SL), puis mise à la place de l'ancienne.
enum Maj {
    static func chercher() -> String? { let r = web(Licence.API + "/v1/agent/update?os=mac&version=\(version())&machine=\(MACHINE)", 10); guard r.0 == 200, let d = try? JSONSerialization.jsonObject(with: Data(r.1.utf8)) as? D, d["update_available"] as? Bool == true else { return nil }; return d["latest"] as? String }
    static func installer() -> D {
        let t = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path + "/agent-maj"; try? FM.removeItem(atPath: t); try? FM.createDirectory(atPath: t, withIntermediateDirectories: true); let z = t + "/a.dmg", m = t + "/dmg"
        guard lancer("/usr/bin/curl", ["-sfL", "-m", "300", "-o", z, Licence.API + "/v1/agent/download?os=mac"], 310).ok, lancer("/usr/bin/hdiutil", ["attach", z, "-nobrowse", "-readonly", "-mountpoint", m], 60).ok else { return rep(false, "Le téléchargement n'a pas marché. Vérifiez Internet, puis réessayez.") }
        let a1 = t + "/Agent virtuel.app"; lancer("/usr/bin/ditto", [m + "/Agent virtuel.app", a1], 60); lancer("/usr/bin/hdiutil", ["detach", m, "-force"], 30); guard Aide.signee(a1) else { return rep(false, "Ce fichier n'est pas signé par SecureeTech : je ne l'installe pas.") }
        let ici = Bundle.main.bundlePath; if FM.isWritableFile(atPath: (ici as NSString).deletingLastPathComponent), FM.isWritableFile(atPath: ici) { let v = ici + ".ancien"; try? FM.removeItem(atPath: v); do { try FM.moveItem(atPath: ici, toPath: v); try FM.moveItem(atPath: a1, toPath: ici); try? FM.removeItem(atPath: v) } catch { try? FM.moveItem(atPath: v, toPath: ici); return rep(false, "Le Mac refuse de remplacer l'ancienne version.") } } else { do { if try !Aide.root("remplace", [a1.hasPrefix("/private") ? a1 : "/private" + a1]).ok { return rep(false, "Le Mac refuse de remplacer l'ancienne version.") } } catch { return rep(false, "Le Mac n'a pas eu votre accord.") } }
        DispatchQueue.global().async { sh("(sleep 2; /usr/bin/open \(cite(ici))) >/dev/null 2>&1 &", 5); DispatchQueue.main.async { Appli.quitter = true; NSApp.terminate(nil) } }; return rep(true, "La nouvelle version s'ouvre.")
    }
}
