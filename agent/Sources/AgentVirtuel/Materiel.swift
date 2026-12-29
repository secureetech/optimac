import AppKit
import Carbon
import CoreAudio

/// Son, micro, caméra, Bluetooth, clavier, souris, écran, disques branchés, batterie.
enum Son {
    static func prop(_ s: AudioObjectPropertySelector, _ p: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress { AudioObjectPropertyAddress(mSelector: s, mScope: p, mElement: 0) }
    static func appareils(_ entree: Bool) -> [(id: AudioDeviceID, nom: String, interne: Bool)] {
        var ad = prop(kAudioHardwarePropertyDevices), t: UInt32 = 0; let o = AudioObjectID(kAudioObjectSystemObject); guard AudioObjectGetPropertyDataSize(o, &ad, 0, nil, &t) == 0, t > 0 else { return [] }
        var l = [AudioDeviceID](repeating: 0, count: Int(t) / 4); AudioObjectGetPropertyData(o, &ad, 0, nil, &t, &l)
        return l.compactMap { d in var f = prop(kAudioDevicePropertyStreams, entree ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput), n: UInt32 = 0; guard AudioObjectGetPropertyDataSize(d, &f, 0, nil, &n) == 0, n > 0 else { return nil }
            var q = prop(kAudioObjectPropertyName), s: CFString = "" as CFString, m = UInt32(MemoryLayout<CFString>.size); withUnsafeMutablePointer(to: &s) { _ = AudioObjectGetPropertyData(d, &q, 0, nil, &m, $0) }
            var w = prop(kAudioDevicePropertyTransportType), y: UInt32 = 0, z: UInt32 = 4; AudioObjectGetPropertyData(d, &w, 0, nil, &z, &y); return (d, s as String, y == kAudioDeviceTransportTypeBuiltIn) }
    }
    static func courant(_ entree: Bool) -> AudioDeviceID { var ad = prop(entree ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice), d: AudioDeviceID = 0, t: UInt32 = 4; AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &ad, 0, nil, &t, &d); return d }
    static func choisir(_ d: AudioDeviceID, _ entree: Bool) { var ad = prop(entree ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice), x = d; AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &ad, 0, nil, 4, &x) }
    static func volume() -> (sortie: Int?, entree: Int?, muet: Bool) { let t = script("get volume settings", 8).txt; return (trouve("output volume:(\\d+)", t).flatMap { Int($0[1]) }, trouve("input volume:(\\d+)", t).flatMap { Int($0[1]) }, t.contains("output muted:true")) }
    static func petitSon() { NSSound(contentsOfFile: "/System/Library/Sounds/Glass.aiff", byReference: true)?.play() }
    static func lire() -> D {
        let l = appareils(false), v = volume(); if l.isEmpty { return ["ok": true, "ctrl": [ko("Le Mac ne voit ni haut-parleur ni casque", "Le service du son est peut-être arrêté.", rep: "sonfond", piece: "son")]] }
        var c: [D] = [v.muet ? ko("Le son est coupé", "Quelqu'un a appuyé sur la touche muet.", rep: "sonfond") : bon("Le son n'est pas coupé")]; if let n = v.sortie { c.append(n < 15 ? ko("Le volume est très bas : \(n) %", "On n'entend presque rien.", rep: "sonfond") : bon("Le volume est à \(n) %")) }
        let d = courant(false), x = l.first { $0.id == d }; if let x { c.append(x.interne || l.allSatisfy { !$0.interne } ? bon("Le son sort par : \(x.nom)") : ko("Le son part vers « \(x.nom) »", "Si ce n'est pas voulu, je le remets sur les haut-parleurs du Mac.", rep: "sonfond", reg: "son")) }
        c.append(sh("pgrep -x coreaudiod").ok ? bon("Le service du son marche") : ko("Le service du son est arrêté", "Aucun logiciel ne peut faire de bruit.", rep: "sonfond")); return ["ok": true, "ctrl": c]
    }
    static func reparer() throws -> D {
        if appareils(false).isEmpty { try Aide.root("son"); sleep(4) }; guard let h = appareils(false).first(where: { $0.interne }) ?? appareils(false).first else { return rep(false, "Le Mac ne voit ni haut-parleur ni casque. Redémarrez-le, puis réessayez.", ["piece": "son"]) }
        try Aide.root("son"); sleep(3); choisir(h.id, false); script("set volume output volume 60\nset volume without output muted", 8); usleep(400_000); petitSon(); sleep(1); let v = volume()
        return v.muet ? rep(false, "Le son reste coupé. Votre écran ou votre télé règle peut-être son propre volume.", ["reg": "son"]) : rep(true, "Le son est relancé, à 60 %, sur : \(h.nom). J'ai joué un petit son.")
    }
    static func micLire() -> D {
        let l = appareils(true), v = volume(); var c: [D] = [l.isEmpty ? ko("Le Mac ne voit aucun micro", "Branchez un casque avec micro. Un Mac mini ou un Mac de bureau n'en a pas toujours un.", piece: "mic") : bon("Micro trouvé : \(l.first { $0.id == courant(true) }?.nom ?? l[0].nom)")]
        if let n = v.entree, !l.isEmpty { c.append(n < 25 ? ko("Le micro est réglé très bas : \(n) %", "On vous entend à peine.", rep: "micfond") : bon("Le micro est à \(n) %")) }
        let k = lancer("/usr/sbin/system_profiler", ["SPCameraDataType"], 20).txt, n = trouve("^    (\\S.*):$", k)?[1]; c.append(n == nil ? ko("Le Mac ne voit aucune caméra", "Elle est peut-être bloquée par un autre logiciel.", rep: "micfond", piece: "mic") : bon("Caméra trouvée : \(n!)")); return ["ok": true, "ctrl": c]
    }
    static func micReparer() throws -> D {
        try Aide.root("camera"); if let m = appareils(true).first(where: { $0.interne }) ?? appareils(true).first { if courant(true) == 0 { choisir(m.id, true) } }; script("set volume input volume 80", 8)
        return rep(true, "Le micro est monté à 80 % et la caméra est relancée. Fermez votre logiciel d'appel, puis rouvrez-le. S'il ne marche toujours pas, vérifiez qu'il est coché dans Confidentialité, Micro et Appareil photo.")
    }
}

enum Appareils {
    static func blueEtat() -> (la: Bool, allume: Bool, noms: [String]) { let t = lancer("/usr/sbin/system_profiler", ["SPBluetoothDataType"], 20).txt; let c = trouve("(?:^ +Connected:\\n)((?:.*\\n)*?)(?: +Not Connected:|\\z)", t)?[1] ?? ""; return (a("(Address|State|Chipset):", t), a("(State: On|Bluetooth Power: On)", t), tous("^ {10}(\\S.*):$", c).map { $0[1] }) }
    static func blueLire() -> D { let e = blueEtat(); if !e.la { return ["ok": true, "ctrl": [ko("Le Mac ne voit pas son Bluetooth", "Le service est peut-être bloqué.", rep: "bluefond", piece: "blue")]] }; return ["ok": true, "ctrl": [e.allume ? bon("Le Bluetooth est allumé") : ko("Le Bluetooth est éteint", "Aucun appareil ne peut se connecter.", rep: "bluefond", reg: "bluetooth"), bon(e.noms.isEmpty ? "Aucun appareil connecté en ce moment" : "Connecté : \(e.noms.joined(separator: ", "))")]] }
    /// Allume le Bluetooth par la fonction du système, absente de la documentation : si elle disparaît, on ouvre le réglage.
    static func blueAllumer() { guard let h = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_NOW), let f = dlsym(h, "IOBluetoothPreferenceSetControllerPowerState") else { return }; typealias F = @convention(c) (Int32) -> Void; unsafeBitCast(f, to: F.self)(1) }
    static func blueReparer() throws -> D { try Aide.root("bluetooth"); blueAllumer(); sleep(3); let e = blueEtat(); return e.la && e.allume ? rep(true, "Le Bluetooth est relancé. Éteignez puis rallumez votre appareil : il doit se reconnecter.") : rep(false, "Le Bluetooth ne se rallume pas tout seul. Allumez-le dans la page qui s'ouvre, puis réessayez.", ["reg": "bluetooth", "piece": "blue"]) }

    // ── clavier ──
    static func clavier() -> String { guard let s = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(), let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { return "" }; return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String }
    static func francais() -> Bool { let f = [kTISPropertyInputSourceID: "com.apple.keylayout.French"] as CFDictionary; for tout in [false, true] { guard let l = TISCreateInputSourceList(f, tout)?.takeRetainedValue() as? [TISInputSource], let s = l.first else { continue }; if tout { TISEnableInputSource(s) }; if TISSelectInputSource(s) == noErr { return true } }; return false }
    static func acces(_ k: String) -> Bool { defaut("com.apple.universalaccess", k) == "1" }
    static func clavLire() -> D {
        let k = clavier(), n = k.replacingOccurrences(of: "com.apple.keylayout.", with: ""); var c: [D] = [a("French|Belgian|SwissFrench|Canadian", k) ? bon("Le clavier est en français") : ko("Le clavier est en « \(n) »", "Les lettres ne sont pas à leur place.", rep: "clavfr", reg: "clavier")]
        c.append(acces("slowKey") ? ko("Les touches lentes sont allumées", "Il faut appuyer longtemps sur chaque touche.", rep: "clavfond", reg: "accessibilite") : bon("Les touches lentes sont éteintes")); c.append(acces("stickyKey") ? ko("Les touches se bloquent entre elles", "C'est une aide d'accessibilité.", rep: "clavfond", reg: "accessibilite") : bon("Les touches ne se bloquent pas entre elles")); c.append(acces("mouseDriver") ? ko("Le pavé des chiffres déplace la souris", "C'est une aide d'accessibilité.", rep: "clavfond", reg: "pointeur") : bon("Les chiffres marchent normalement")); return ["ok": true, "ctrl": c]
    }
    static func clavReparer() -> D {
        let ok = francais(); for k in ["slowKey", "stickyKey", "mouseDriver"] where acces(k) { lancer("/usr/bin/defaults", ["write", "com.apple.universalaccess", k, "-bool", "false"], 6) }; let r = ["slowKey", "stickyKey", "mouseDriver"].filter(acces)
        if !r.isEmpty { return rep(false, "Le clavier est en français. macOS me laisse lire les aides du clavier, mais pas les couper : éteignez « Touches lentes » et « Touches à auto-maintien » dans la page qui s'ouvre.", ["reg": "accessibilite", "guide": "Il faut appuyer longtemps sur les touches", "titre": "Il reste un clic"]) }
        return ok ? rep(true, "Le clavier est en français, et rien ne bloque les touches.") : rep(false, "Je n'ai pas réussi à choisir le français. Ajoutez-le dans la page qui s'ouvre.", ["reg": "clavier", "piece": "clav"])
    }
    // ── souris ──
    static func sourisLire() -> D {
        let v = Double(defaut("-g", "com.apple.mouse.scaling")) ?? 1, d = Double(defaut("-g", "com.apple.mouse.doubleClickThreshold")) ?? 0.5; var c: [D] = [v < 0 || v > 4 ? ko("La vitesse de la souris est anormale", "La flèche va trop vite ou trop lentement.", rep: "sourisfond") : bon("La vitesse de la souris est normale"), d < 0.25 ? ko("Le double-clic est réglé très vite", "Il faut cliquer deux fois presque en même temps.", rep: "sourisfond") : bon("Le double-clic est normal")]
        if PORTABLE { c.append(acces("mouseDriverIgnoreTrackpad") ? ko("Le pavé du Mac est coupé quand une souris est branchée", "C'est un réglage d'accessibilité.", rep: "sourisfond", reg: "pointeur") : bon("Le pavé du Mac n'est pas coupé")) }; for (n, p) in piles() where p < 15 { c.append(ko("La batterie de « \(n) » est presque vide : \(p) %", "Rechargez-la ou changez la pile.", q: "La souris ou le pavé ne marche plus")) }; return ["ok": true, "ctrl": c]
    }
    static func piles() -> [(String, Int)] { let t = lancer("/usr/sbin/ioreg", ["-r", "-l", "-k", "BatteryPercent", "-w0"], 10).txt; return t.components(separatedBy: "+-o ").compactMap { b in guard let p = trouve("\"BatteryPercent\" = (\\d+)", b).flatMap({ Int($0[1]) }), let n = trouve("\"Product\" = \"([^\"]+)\"", b)?[1] else { return nil }; return (n, p) } }
    static func sourisReparer() throws -> D {
        for (k, x) in [("com.apple.mouse.scaling", "1.5"), ("com.apple.trackpad.scaling", "1.5"), ("com.apple.mouse.doubleClickThreshold", "0.8")] { lancer("/usr/bin/defaults", ["write", "-g", k, "-float", x], 6) }; try Aide.root("bluetooth"); blueAllumer(); sleep(3); activer()
        if acces("mouseDriverIgnoreTrackpad") { return rep(false, "La vitesse est remise. Le pavé reste coupé par un réglage : éteignez « Ignorer le trackpad intégré » dans la page qui s'ouvre.", ["reg": "pointeur", "titre": "Il reste un clic", "guide": "Le pavé du Mac ne clique plus"]) }
        return rep(true, "La vitesse et le double-clic sont remis à la normale, et le Bluetooth est relancé. Éteignez puis rallumez une souris sans fil.") }
    static func defile() -> D { let n = defaut("-g", "com.apple.swipescrolldirection") != "0"; lancer("/usr/bin/defaults", ["write", "-g", "com.apple.swipescrolldirection", "-bool", n ? "false" : "true"], 6); activer(); return rep(true, "Le sens est changé. S'il ne change pas tout de suite, fermez la session puis rouvrez-la.") }
    /// Demande au Mac de relire les réglages sans fermer la session.
    static func activer() { lancer("/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings", ["-u"], 10) }

    // ── écran ──
    static func ecranLire() -> D {
        var c: [D] = [bon(pluriel(NSScreen.screens.count, "écran") + " trouvé" + (NSScreen.screens.count > 1 ? "s" : ""))]; c.append(acces("whiteOnBlack") ? ko("Les couleurs sont inversées", "C'est une aide d'accessibilité.", rep: "ecranfond", reg: "affichage") : bon("Les couleurs ne sont pas inversées")); c.append(acces("grayscale") ? ko("L'écran est en noir et blanc", "Un filtre de couleur est allumé.", rep: "ecranfond", reg: "affichage") : bon("L'écran est en couleurs")); c.append(acces("closeViewZoomedIn") ? ko("Le zoom de l'écran est allumé", "Tout est agrandi et bouge avec la souris.", rep: "ecranfond", reg: "zoom") : bon("Le zoom est éteint")); return ["ok": true, "ctrl": c]
    }
    static func ecranReparer() -> D {
        for k in ["whiteOnBlack", "grayscale", "closeViewZoomedIn"] where acces(k) { lancer("/usr/bin/defaults", ["write", "com.apple.universalaccess", k, "-bool", "false"], 6) }; sh("killall -u \(cite(NSUserName())) Dock SystemUIServer 2>/dev/null", 8); lancer("/usr/bin/caffeinate", ["-u", "-t", "1"], 5); let r = ["whiteOnBlack", "grayscale", "closeViewZoomedIn"].filter(acces)
        return r.isEmpty ? rep(true, "L'affichage est relancé. Si un autre écran manque, débranchez son câble, attendez cinq secondes, puis rebranchez-le.") : rep(false, "Il reste un réglage que macOS réserve à vous : enlevez le zoom, l'inversion ou les filtres dans la page qui s'ouvre.", ["reg": r.contains("closeViewZoomedIn") ? "zoom" : "affichage", "titre": "Il reste un clic", "guide": "Les couleurs de l'écran sont inversées ou grises"])
    }
    static func clair() -> D { lancer("/usr/bin/defaults", ["delete", "-g", "AppleInterfaceStyle"], 6); lancer("/usr/bin/defaults", ["delete", "-g", "AppleInterfaceStyleSwitchesAutomatically"], 6); let r = script("tell application \"System Events\" to tell appearance preferences to set dark mode to false", 30); return r.ok ? rep(true, "L'apparence claire est remise.") : rep(false, "Choisissez Clair dans la page qui s'ouvre.", ["reg": "apparence"]) }

    // ── clés et disques branchés ──
    struct Vol { var id = "", nom = "", monte = "", fs = "", lecture = false, taille = "" }
    static func volumes() -> [Vol] {
        guard let d = try? PropertyListSerialization.propertyList(from: Data(lancer("/usr/sbin/diskutil", ["list", "-plist", "external"], 20).txt.utf8), format: nil) as? D, let l = d["AllDisksAndPartitions"] as? [D] else { return [] }
        let p = l.flatMap { x in ((x["Partitions"] as? [D]) ?? []) + ((x["APFSVolumes"] as? [D]) ?? []) + ((x["Partitions"] as? [D])?.isEmpty == false ? [] : [x]) }
        return p.compactMap { x in guard let i = x["DeviceIdentifier"] as? String, !a("(EFI|Boot|Recovery|MSR|Apple_partition_map|Reserved)", (x["Content"] as? String ?? "") + (x["VolumeName"] as? String ?? "")) else { return nil }; let t = lancer("/usr/sbin/diskutil", ["info", i], 15).txt; if a("Disk Size: +0", t) || a("Cryptex|Mount Point: +/(System|private/var/run)", t) { return nil }
            if a("Protocol: +Disk Image", t), !(ESSAI_AUTO && a("Volume Name: +CLE", t)) { return nil } // une image disque n'est pas une clé
            let vn = trouve("Volume Name: +(.+)", t)?[1].trimmingCharacters(in: .whitespaces) ?? "", tl = trouve("(?:Disk|Volume Total) S[ip][za]\\w*: +([0-9.]+ .B)", t)?[1].replacingOccurrences(of: "B", with: "o") ?? ""
            return Vol(id: i, nom: vn.isEmpty || vn.hasPrefix("Not applicable") ? "disque sans nom de \(tl)" : vn, monte: trouve("Mount Point: +(/.+)", t)?[1] ?? "", fs: trouve("(?:File System Personality|Type \\(Bundle\\)): +(\\S+)", t)?[1] ?? "", lecture: a("(Volume Read-Only|Media Read-Only): +Yes", t), taille: tl) }
    }
    static func usbLire() -> D {
        let l = volumes(); if l.isEmpty { return ["ok": true, "ctrl": [ko("Le Mac ne voit aucune clé ni aucun disque", "Branchez l'appareil, ou essayez une autre prise. Si le Mac demande d'autoriser l'accessoire, acceptez.", rep: "usbfond", piece: "usb")]] }
        return ["ok": true, "ctrl": l.map { v in if v.monte.isEmpty { return ko("« \(v.nom) » est branché, mais pas ouvert", "Le Mac le voit. Je peux l'ouvrir, ou le réparer.", rep: "usbfond") }; if a("ntfs", v.fs) { return ko("« \(v.nom) » est préparé pour Windows", "Le Mac sait le lire, mais pas écrire dessus.", q: "Je ne peux rien copier sur ma clé ou mon disque") }; if v.lecture { return ko("« \(v.nom) » refuse l'écriture", "Regardez s'il a un petit verrou sur le côté.", rep: "usbfond") }; return bon("« \(v.nom) » est ouvert et marche") }]
    }
    static func usbReparer() throws -> D {
        let l = volumes(); if l.isEmpty { return rep(false, "Je ne vois aucun disque branché. Essayez une autre prise et un autre câble.", ["piece": "usb"]) }; var f: [String] = [], rate: [String] = []
        for v in l { if v.monte.isEmpty { if lancer("/usr/sbin/diskutil", ["mount", v.id], 60).ok { f.append("J'ai ouvert « \(v.nom) »."); continue }; try Aide.root("reparedisque", [v.id]); if lancer("/usr/sbin/diskutil", ["mount", v.id], 60).ok { f.append("J'ai réparé et ouvert « \(v.nom) ».") } else { rate.append(v.nom) } } else if a("ntfs", v.fs) { f.append("« \(v.nom) » est préparé pour Windows : le Mac le lit, mais n'écrit pas dessus.") } else if v.lecture { try Aide.root("reparedisque", [v.id]); f.append("J'ai vérifié « \(v.nom) ».") } else { f.append("« \(v.nom) » marche.") } }
        return rate.isEmpty ? rep(true, f.joined(separator: " ")) : rep(false, (f + ["« \(rate[0]) » ne s'ouvre pas. S'il contient des fichiers importants, ne l'effacez pas et n'acceptez pas de l'initialiser."]).joined(separator: " "), ["piece": "usb"])
    }
    // ── batterie ──
    static func batt() -> (cycles: Int, etat: String, sante: Int, charge: Int, branche: Bool)? {
        let t = lancer("/usr/sbin/system_profiler", ["SPPowerDataType"], 20).txt; guard let c = trouve("Cycle Count: (\\d+)", t).flatMap({ Int($0[1]) }) else { return nil }; let i = lancer("/usr/sbin/ioreg", ["-rn", "AppleSmartBattery", "-w0"], 10).txt
        let m = trouve("\"AppleRawMaxCapacity\" = (\\d+)", i).flatMap { Double($0[1]) } ?? 0, d = trouve("\"DesignCapacity\" = (\\d+)", i).flatMap { Double($0[1]) } ?? 0; let s = trouve("Maximum Capacity: (\\d+)", t).flatMap { Int($0[1]) } ?? (d > 0 ? Int(m / d * 100) : 0)
        return (c, trouve("Condition: (.+)", t)?[1] ?? "", s, trouve("State of Charge \\(%\\): (\\d+)", t).flatMap { Int($0[1]) } ?? 0, a("Connected: Yes", t))
    }
    static func battLire() -> D { guard let b = batt() else { return ["ok": true, "ctrl": [bon("Ce Mac n'a pas de batterie")]] }; let use = !a("normal|good", b.etat) || (b.sante > 0 && b.sante < 80); return ["ok": true, "ctrl": [use ? ko("La batterie est usée", "Elle garde \(b.sante) % de sa force du début. Elle est à faire remplacer.", rep: "batterie") : bon("La batterie est en bon état\(b.sante > 0 ? " : \(b.sante) %" : "")")]] }
    static func battVoir() -> D { guard let b = batt() else { return rep(true, "Ce Mac n'a pas de batterie.", ["titre": "Pas de batterie"]) }; let use = !a("normal|good", b.etat) || (b.sante > 0 && b.sante < 80)
        return rep(true, use ? "Elle ne tient plus comme avant. Un centre Apple ou un réparateur peut la remplacer. Le Mac marche encore sur le chargeur." : "Elle va bien.", ["titre": use ? "La batterie est usée" : "La batterie est en bon état", "table": [["Force restante", b.sante > 0 ? "\(b.sante) %" : "inconnue"], ["Charges complètes", "\(b.cycles)"], ["Charge en ce moment", "\(b.charge) %"], ["Chargeur", b.branche ? "Branché" : "Débranché"]], "aide": "Une batterie de Mac récente est prévue pour 1 000 charges complètes."]) }
}
