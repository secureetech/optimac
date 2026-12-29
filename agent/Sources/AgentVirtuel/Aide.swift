import Foundation
import Darwin

/// Les gestes qui demandent l'accord du Mac. Le mot de passe est demandé une seule fois par ouverture :
/// une copie de ce programme tourne alors avec les droits d'administrateur et s'arrête avec la fenêtre.
/// Elle n'accepte que les gestes de cette liste, par leur nom, et seulement de la fenêtre qui l'a lancée.
enum Aide {
    static var fd: Int32 = -1
    static let verrou = NSLock()
    struct Refus: Error {}

    /// Fait un geste protégé. Lève Refus si le client dit non.
    @discardableResult static func root(_ nom: String, _ args: [String] = []) throws -> Sortie {
        verrou.lock(); defer { verrou.unlock() }
        if getuid() == 0 { return geste(nom, args) }
        if fd < 0 { try demarrer() }
        guard ecrire(fd, json([nom] + args)), let l = lire(fd), let d = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [Any], d.count == 3 else { close(fd); fd = -1; return Sortie(code: -1, txt: "", err: "aide perdue") }
        return Sortie(code: Int32((d[0] as? NSNumber)?.intValue ?? -1), txt: d[1] as? String ?? "", err: d[2] as? String ?? "")
    }
    static func adresse(_ uid: uid_t, _ pid: pid_t) -> String { "/var/run/secureetech-agent-\(uid)-\(pid).sock" }
    private static func demarrer() throws {
        let moi = Bundle.main.executablePath ?? CommandLine.arguments[0], c = "\(cite(moi)) --aide \(getuid()) \(getpid()) >/dev/null 2>&1 &"
        if ProcessInfo.processInfo.environment["AGENT_SUDO"] != nil, ESSAI_AUTO { sh("sudo -n " + c, 10) } else {
            let e = c.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            var compte = ""
            #if ESSAI
            if let p = ProcessInfo.processInfo.environment["AGENT_COMPTE"] { compte = " user name \"essai\" password \"\(p)\"" }
            #endif
            let r = script("do shell script \"\(e)\"\(compte) with prompt \"L'Agent virtuel SecureeTech a besoin de votre accord pour réparer.\" with administrator privileges", 180)
            if !r.ok { noter("accord : \(r.err)"); throw Refus() }
        }
        for _ in 0..<40 { usleep(150_000); let s = prise(adresse(getuid(), getpid())); if s >= 0 { var u: uid_t = 1, g: gid_t = 1; if getpeereid(s, &u, &g) == 0, u == 0 { fd = s; return }; close(s) } }
        throw Refus()
    }
    private static func adr(_ p: String) -> sockaddr_un { var s = sockaddr_un(); s.sun_family = sa_family_t(AF_UNIX); withUnsafeMutablePointer(to: &s.sun_path) { q in q.withMemoryRebound(to: CChar.self, capacity: 104) { _ = strlcpy($0, p, 104) } }; return s }
    private static func prise(_ p: String) -> Int32 { let s = socket(AF_UNIX, SOCK_STREAM, 0); var x = adr(p); let r = withUnsafePointer(to: &x) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }; if r != 0 { close(s); return -1 }; return s }
    private static func ecrire(_ f: Int32, _ t: String) -> Bool { var d = Array(t.replacingOccurrences(of: "\n", with: "\\n").utf8); d.append(10); var n = 0; while n < d.count { let k = d[n...].withUnsafeBytes { write(f, $0.baseAddress, $0.count) }; if k <= 0 { return false }; n += k }; return true }
    private static func lire(_ f: Int32) -> String? { var d = [UInt8](), c = [UInt8](repeating: 0, count: 4096); while true { let k = read(f, &c, 4096); if k <= 0 { return nil }; d += c[0..<k]; if d.last == 10 { return String(decoding: d.dropLast(), as: UTF8.self) }; if d.count > 4_000_000 { return nil } } }

    /// Côté administrateur.
    static func servir(_ uid: uid_t, _ pid: pid_t) -> Never {
        guard getuid() == 0, uid > 0 else { exit(1) }
        signal(SIGPIPE, SIG_IGN); signal(SIGHUP, SIG_IGN); let p = adresse(uid, pid); unlink(p); UTIL = uid
        let s = socket(AF_UNIX, SOCK_STREAM, 0); var x = adr(p); umask(0o177)
        guard withUnsafePointer(to: &x, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }) == 0, chown(p, uid, 20) == 0, listen(s, 1) == 0 else { exit(2) }
        umask(0o022); alarm(30); let c = accept(s, nil, nil); alarm(0); unlink(p); close(s)
        var u: uid_t = 0, g: gid_t = 0, q: pid_t = 0, t = socklen_t(MemoryLayout<pid_t>.size)
        guard c >= 0, getpeereid(c, &u, &g) == 0, u == uid, getsockopt(c, SOL_LOCAL, LOCAL_PEERPID, &q, &t) == 0, q == pid else { exit(3) }
        while let l = lire(c) {
            guard let d = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String], let n = d.first else { break }
            let r = geste(n, Array(d.dropFirst())); if !ecrire(c, json([r.code, String(r.txt.prefix(200_000)), String(r.err.prefix(4000))])) { break }
        }
        exit(0)
    }
    static var UTIL: uid_t = getuid()
    private static func nom(_ s: String) -> Bool { a("^[A-Za-z0-9_.()+-]{1,120}$", s) && !s.hasPrefix("-") }
    private static func service(_ s: String) -> Bool { !s.isEmpty && !s.hasPrefix("-") && s.count < 80 && !s.contains("\n") }
    /// Dossier du client seulement : ni système, ni lien qui en sort.
    private static func chez(_ p: String) -> Bool { let r = URL(fileURLWithPath: p).resolvingSymlinksInPath().path; let m = getpwuid(UTIL).map { String(cString: $0.pointee.pw_dir) } ?? "/Users/x"; return !p.contains("..") && (r.hasPrefix(m + "/") || r.hasPrefix("/Volumes/") || r.hasPrefix("/Users/Shared/")) && !a("^/Volumes/[^/]+/(System|Library|usr|bin|sbin|private)(/|$)", r) }

    static func geste(_ n: String, _ v: [String]) -> Sortie {
        let non = Sortie(code: -2, txt: "", err: "geste refusé"), x = v.first ?? ""
        switch n {
        case "rien": return Sortie(code: 0, txt: "", err: "")
        case "cups": return sh("/usr/bin/cancel -a -x; launchctl kickstart -k system/org.cups.cupsd || (killall cupsd; launchctl load -w /System/Library/LaunchDaemons/org.cups.cupsd.plist); sleep 2; /usr/bin/lpstat -r", 40)
        case "impmarche": guard nom(x) else { return non }; return sh("/usr/sbin/cupsenable \(cite(x)); /usr/sbin/cupsaccept \(cite(x))", 20)
        case "impa4": guard nom(x) else { return non }; return lancer("/usr/sbin/lpadmin", ["-p", x, "-o", "media-default=iso_a4_210x297mm", "-o", "PageSize=A4"], 20)
        case "impadresse": guard v.count == 2, nom(x), a("^(ipps?|dnssd|socket|lpd|usb)://[^\\s'\"`$;&|<>]+$", v[1]) else { return non }; return lancer("/usr/sbin/lpadmin", ["-p", x, "-v", v[1], "-E"], 30)
        case "impajout": guard v.count == 3, nom(x), a("^(ipps?|dnssd|usb|ippusb)://[^\\s'\"`$;&|<>]+$", v[1]), service(v[2]) else { return non }; return lancer("/usr/sbin/lpadmin", ["-p", x, "-E", "-v", v[1], "-m", "everywhere", "-D", v[2], "-o", "printer-is-shared=false"], 60)
        case "impretire": guard nom(x) else { return non }; return lancer("/usr/sbin/lpadmin", ["-x", x], 20)
        case "impdefaut": guard nom(x) else { return non }; return lancer("/usr/sbin/lpadmin", ["-d", x], 20)
        case "impusb": return lancer("/usr/sbin/lpinfo", ["-l", "-v"], 30)
        case "dhcp": guard a("^en\\d+$", x) else { return non }; return sh("ipconfig set \(x) DHCP", 20)
        case "annuaire": return sh("dscacheutil -flushcache; killall -HUP mDNSResponder", 15)
        case "wifi": guard a("^en\\d+$", x) else { return non }; return sh("networksetup -setairportpower \(x) off; sleep 2; networksetup -setairportpower \(x) on; sleep 6", 30)
        case "detours": guard service(x) else { return non }; for o in ["-setwebproxystate", "-setsecurewebproxystate", "-setsocksfirewallproxystate", "-setautoproxystate", "-setproxyautodiscovery"] { lancer("/usr/sbin/networksetup", [o, x, "off"], 10) }; return Sortie(code: 0, txt: "", err: "")
        case "dns": guard service(x), v.count == 2, ["empty", "secours"].contains(v[1]) else { return non }; return lancer("/usr/sbin/networksetup", ["-setdnsservers", x] + (v[1] == "empty" ? ["empty"] : ["9.9.9.9", "1.1.1.1"]), 10)
        case "adresseauto": guard service(x) else { return non }; return lancer("/usr/sbin/networksetup", ["-setdhcp", x], 15)
        case "serviceon": guard service(x) else { return non }; return lancer("/usr/sbin/networksetup", ["-setnetworkserviceenabled", x, "on"], 15)
        case "hosts": let f = "/etc/hosts"; guard let t = try? String(contentsOfFile: f, encoding: .utf8) else { return non }; let g = t.components(separatedBy: "\n").filter { !Reseau.detourne($0) }; guard g.count < t.components(separatedBy: "\n").count else { return Sortie(code: 0, txt: "0", err: "") }; try? t.write(toFile: "/etc/hosts.agent", atomically: true, encoding: .utf8); do { try g.joined(separator: "\n").write(toFile: f, atomically: false, encoding: .utf8) } catch { return non }; return Sortie(code: 0, txt: "1", err: "")
        case "son": return sh("killall coreaudiod", 10)
        case "camera": return sh("killall VDCAssistant AppleCameraAssistant cameracaptured UVCAssistant 2>/dev/null; true", 10)
        case "bluetooth": return sh("pkill bluetoothd; sleep 3; true", 15)
        case "heure": return sh("systemsetup -setnetworktimeserver time.apple.com; systemsetup -setusingnetworktime on; sntp -sS time.apple.com", 40)
        case "maj": return sh("killall softwareupdated softwareupdate_notify_agent 2>/dev/null; launchctl kickstart -k system/com.apple.softwareupdated 2>/dev/null; rm -rf /Library/Updates/* 2>/dev/null; rm -f /Library/Preferences/com.apple.SoftwareUpdate.CatalogURL.plist; defaults delete /Library/Preferences/com.apple.SoftwareUpdate CatalogURL 2>/dev/null; softwareupdate --clear-catalog 2>/dev/null; true", 60)
        case "recherche": return sh("mdutil -i on /; mdutil -E /", 60)
        case "menage": return sh("find /private/var/log -name '*.gz' -mtime +7 -delete 2>/dev/null; find /Library/Logs/DiagnosticReports -mtime +14 -type f -delete 2>/dev/null; rm -rf /Library/Caches/com.apple.iconservices.store 2>/dev/null; true", 60)
        case "copies": return sh("tmutil thinlocalsnapshots / 60000000000 4", 180)
        case "memoire": return lancer("/usr/sbin/purge", [], 60)
        case "disque": return lancer("/usr/sbin/diskutil", ["verifyVolume", "/"], 900)
        case "reparedisque": guard a("^disk\\d+(s\\d+)*$", x) else { return non }; let i = lancer("/usr/sbin/diskutil", ["info", x], 20).txt; guard a("Device Location: +External", i) else { return non }; return lancer("/usr/sbin/diskutil", ["repairVolume", x], 900)
        case "sauvegarde": return sh("rm -f /private/var/db/.TimeMachine.*Backup* 2>/dev/null; tmutil stopbackup; sleep 2; killall backupd 2>/dev/null; tmutil enable; tmutil startbackup --auto", 60)
        case "droits": guard chez(x) else { return non }; return sh("chflags -R nouchg \(cite(x)); chmod -RN \(cite(x)); chown -R \(UTIL) \(cite(x)) && chmod -R u+rwX \(cite(x))", 600)
        case "rosetta": return lancer("/usr/sbin/softwareupdate", ["--install-rosetta", "--agree-to-license"], 600)
        case "intrus": guard a("^/Library/(LaunchAgents|LaunchDaemons)/[^/]+\\.plist$", x), !a("/com\\.apple\\.", x) else { return non }; let c = "/Library/Application Support/SecureeTech Agent"; try? FM.createDirectory(atPath: c, withIntermediateDirectories: true); lancer("/bin/launchctl", ["bootout", "system", x], 10); return lancer("/bin/mv", ["-n", x, c + "/"], 10)
        case "corbeille": guard a("^/Applications/[^/]+\\.app$", x), !x.contains(".."), let m = getpwuid(UTIL) else { return non }; let c = String(cString: m.pointee.pw_dir) + "/.Trash/", n = (x as NSString).lastPathComponent, d = c + ((la(c + n) ? "\(Int(Date().timeIntervalSince1970)) " : "") + n); let r = lancer("/bin/mv", ["-n", x, d], 60); lancer("/usr/sbin/chown", ["-R", "\(UTIL)", d], 60); return r
        case "remplace": // nouvelle version de l'Agent, signée par la même société
            let dest = "/Applications/Agent virtuel.app", neuf = "/Applications/.agent-neuf.app"; guard a("^/private/var/folders/[^']+/Agent virtuel\\.app$", x) else { return non }
            // on copie d'abord chez l'administrateur, puis on vérifie la copie : elle ne peut plus changer entre les deux
            lancer("/bin/rm", ["-rf", neuf], 30); guard lancer("/usr/bin/ditto", [x, neuf], 120).ok, signee(neuf) else { lancer("/bin/rm", ["-rf", neuf], 30); return non }
            return sh("rm -rf \(cite(dest)) && mv \(cite(neuf)) \(cite(dest)) && chown -R \(UTIL):admin \(cite(dest))", 60)
        default: return non
        }
    }
    /// Signée par ELITE ASSISTANCE SL et acceptée par Apple.
    static func signee(_ p: String) -> Bool { lancer("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=anchor apple generic and certificate leaf[subject.OU] = HY2LAK3454", p], 60).ok }
}
