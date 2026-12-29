import AppKit
import CryptoKit
import Foundation

typealias D = [String: Any]
/// Vrai pendant les essais automatiques : les logiciels ne se rouvrent pas.
let ESSAI_AUTO = ProcessInfo.processInfo.environment["AGENT_ESSAI"] != nil

/// Résultat d'une commande du Mac, sans fenêtre.
struct Sortie { let code: Int32, txt: String, err: String; var ok: Bool { code == 0 } }

@discardableResult
func lancer(_ chemin: String, _ args: [String] = [], _ sec: Double = 60, entree: String? = nil) -> Sortie {
    guard FileManager.default.isExecutableFile(atPath: chemin) else { return Sortie(code: -1, txt: "", err: "absent") }
    let p = Process(); p.executableURL = URL(fileURLWithPath: chemin); p.arguments = args
    var e = ProcessInfo.processInfo.environment; e["LANG"] = "C"; e["LC_ALL"] = "C"; p.environment = e
    let o = Pipe(), r = Pipe(); p.standardOutput = o; p.standardError = r
    if let t = entree { let i = Pipe(); p.standardInput = i; i.fileHandleForWriting.write(Data(t.utf8)); try? i.fileHandleForWriting.close() } else { p.standardInput = FileHandle.nullDevice }
    var a = Data(), b = Data(); let g = DispatchGroup()
    do { try p.run() } catch { return Sortie(code: -1, txt: "", err: error.localizedDescription) }
    for (tuyau, un) in [(o, true), (r, false)] { g.enter(); DispatchQueue.global().async { let d = tuyau.fileHandleForReading.readDataToEndOfFile(); if un { a = d } else { b = d }; g.leave() } }
    let fin = DispatchWorkItem { if p.isRunning { p.terminate(); usleep(500_000); if p.isRunning { kill(p.processIdentifier, SIGKILL) } } }
    DispatchQueue.global().asyncAfter(deadline: .now() + sec, execute: fin)
    p.waitUntilExit(); fin.cancel(); _ = g.wait(timeout: .now() + 3)
    return Sortie(code: p.terminationStatus, txt: String(decoding: a, as: UTF8.self), err: String(decoding: b, as: UTF8.self))
}
@discardableResult func sh(_ s: String, _ sec: Double = 60) -> Sortie { lancer("/bin/sh", ["-c", s], sec) }
func cite(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

let FM = FileManager.default, MAISON = FM.homeDirectoryForCurrentUser.path
func la(_ p: String) -> Bool { FM.fileExists(atPath: p) }
/// Le dossier du logiciel : journal, licence, et ce qui est mis de côté.
let DOSSIER: String = { let p = MAISON + "/Library/Application Support/SecureeTech Agent"; try? FM.createDirectory(atPath: p, withIntermediateDirectories: true); return p }()
func noter(_ t: String) {
    let f = DOSSIER + "/journal.txt", l = "\(ISO8601DateFormatter().string(from: Date())) \(t)\n"
    if let h = FileHandle(forWritingAtPath: f) { h.seekToEndOfFile(); if h.offsetInFile > 300_000 { h.truncateFile(atOffset: 0) }; h.write(Data(l.utf8)); try? h.close() } else { try? l.write(toFile: f, atomically: true, encoding: .utf8) }
}
func json(_ d: Any) -> String { (try? JSONSerialization.data(withJSONObject: d)).map { String(decoding: $0, as: UTF8.self) } ?? "{\"ok\":false}" }

func rep(_ ok: Bool, _ dit: String = "", _ plus: D = [:]) -> D { var d: D = ["ok": ok, "dit": dit]; plus.forEach { d[$0] = $1 }; return d }
/// Un point contrôlé. n : tout va bien ; t, d : le souci, avec les mots du client.
func bon(_ n: String) -> D { ["ok": true, "n": n] }
func ko(_ t: String, _ d: String, rep r: String = "", q: String = "", reg: String = "", piece: String = "") -> D {
    var x: D = ["ok": false, "t": t, "d": d]; if !r.isEmpty { x["rep"] = r }; if !q.isEmpty { x["q"] = q }; if !reg.isEmpty { x["reg"] = reg }; if !piece.isEmpty { x["piece"] = piece }; return x
}
func trouve(_ motif: String, _ s: String) -> [String]? {
    guard let r = try? NSRegularExpression(pattern: motif, options: [.caseInsensitive, .anchorsMatchLines]), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
    return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
}
func tous(_ motif: String, _ s: String) -> [[String]] {
    guard let r = try? NSRegularExpression(pattern: motif, options: [.caseInsensitive, .anchorsMatchLines]) else { return [] }
    return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { m in (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" } }
}
func a(_ motif: String, _ s: String) -> Bool { trouve(motif, s) != nil }
func pluriel(_ n: Int, _ s: String) -> String { "\(n) \(s)\(n > 1 ? "s" : "")" }
func taille(_ o: Int64) -> String { let g = Double(o) / 1e9; if g >= 1 { return String(format: g >= 10 ? "%.0f Go" : "%.1f Go", g).replacingOccurrences(of: ".", with: ",") }; return "\(max(1, o / 1_000_000)) Mo" }

// ── le Mac ──
let VERSION_MAC = ProcessInfo.processInfo.operatingSystemVersion
func version() -> String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0" }
func sysctl(_ n: String) -> String { var t = 0; sysctlbyname(n, nil, &t, nil, 0); guard t > 0 else { return "" }; var b = [CChar](repeating: 0, count: t); sysctlbyname(n, &b, &t, nil, 0); return String(cString: b) }
let PUCE_APPLE: Bool = { var v: Int32 = 0, t = MemoryLayout<Int32>.size; return sysctlbyname("hw.optional.arm64", &v, &t, nil, 0) == 0 && v == 1 }()
let PORTABLE: Bool = sysctl("hw.model").contains("Book") || lancer("/usr/bin/pmset", ["-g", "batt"], 5).txt.contains("InternalBattery")
let MACHINE: String = {
    let r = lancer("/usr/sbin/ioreg", ["-rd1", "-c", "IOPlatformExpertDevice"], 10).txt, u = trouve("\"IOPlatformUUID\" = \"([^\"]+)\"", r)?[1] ?? ProcessInfo.processInfo.hostName
    return "mac-" + SHA256.hash(data: Data(("agent:" + u).utf8)).map { String(format: "%02x", $0) }.joined().prefix(48)
}()
func disqueLibre() -> (libre: Int64, total: Int64) {
    let v = try? URL(fileURLWithPath: MAISON).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey])
    let i = v?.volumeAvailableCapacityForImportantUsage ?? 0
    return (i > 0 ? i : Int64(v?.volumeAvailableCapacity ?? 0), Int64(v?.volumeTotalCapacity ?? 0))
}

// ── logiciels ──
func appChemin(_ id: String) -> String? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.path }
func ouverts(_ id: String) -> [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: id) }
/// Demande poliment de se fermer. force : ferme quand même après l'attente.
@discardableResult func fermer(_ id: String, _ sec: Double = 8, force: Bool = false) -> Bool {
    let l = ouverts(id); if l.isEmpty { return true }; l.forEach { $0.terminate() }
    let h = Date(); while Date().timeIntervalSince(h) < sec { usleep(300_000); if ouverts(id).allSatisfy({ $0.isTerminated }) || ouverts(id).isEmpty { return true } }
    if force { ouverts(id).forEach { $0.forceTerminate() }; usleep(800_000); return ouverts(id).isEmpty }
    return false
}
@discardableResult func ouvrir(_ args: [String]) -> Bool { lancer("/usr/bin/open", args, 15).ok }
/// Met un fichier ou un dossier de côté, sans rien effacer. Rend vrai s'il existait.
@discardableResult func deCote(_ p: String) -> Bool {
    guard la(p) else { return false }
    let d = DOSSIER + "/De côté/" + { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"; return f.string(from: Date()) }(); try? FM.createDirectory(atPath: d, withIntermediateDirectories: true)
    var c = d + "/" + (p as NSString).lastPathComponent, k = 2; while la(c) { c = d + "/\(k) " + (p as NSString).lastPathComponent; k += 1 }
    do { try FM.moveItem(atPath: p, toPath: c); return true } catch { noter("de côté \(p) : \(error.localizedDescription)"); return false }
}
/// Vide un dossier de fichiers temporaires. Rend la place gagnée.
func vider(_ p: String, jours: Double = 0) -> Int64 {
    var n: Int64 = 0; let limite = Date().addingTimeInterval(-jours * 86400)
    for f in (try? FM.contentsOfDirectory(atPath: p)) ?? [] { let c = p + "/" + f; if jours > 0, let d = (try? FM.attributesOfItem(atPath: c))?[.modificationDate] as? Date, d > limite { continue }
        let t = poids(c); if (try? FM.removeItem(atPath: c)) != nil { n += t } }
    return n
}
func poids(_ p: String) -> Int64 { guard let t = lancer("/usr/bin/du", ["-sk", p], 60).txt.split(separator: "\t").first, let k = Int64(t) else { return 0 }; return k * 1024 }
/// AppleScript, dans un programme à part : un logiciel bloqué ne bloque pas l'Agent.
func script(_ s: String, _ sec: Double = 40) -> Sortie { lancer("/usr/bin/osascript", ["-"], sec, entree: s) }
func defaut(_ dom: String, _ cle: String) -> String { let r = lancer("/usr/bin/defaults", ["read", dom, cle], 6); return r.ok ? r.txt.trimmingCharacters(in: .whitespacesAndNewlines) : "" }

// ── réseau ──
func tcp(_ hote: String, _ port: Int, _ sec: Double = 3) -> Bool { lancer("/usr/bin/nc", ["-z", "-G", "\(Int(max(1, sec)))", "-w", "\(Int(max(1, sec)))", hote, "\(port)"], sec + 2).ok }
func web(_ u: String, _ sec: Double = 8) -> (Int, String) {
    let r = lancer("/usr/bin/curl", ["-s", "-m", "\(Int(sec))", "-w", "\n%{http_code}", u], sec + 2).txt, l = r.split(separator: "\n", omittingEmptySubsequences: false)
    return (Int(l.last ?? "0") ?? 0, l.dropLast().joined(separator: "\n"))
}
func internet() -> Bool { let r = web("http://captive.apple.com/hotspot-detect.html", 6); return r.0 == 200 && r.1.contains("Success") }
