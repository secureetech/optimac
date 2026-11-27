import Foundation

/// Fichiers dont le contenu doit être comparé aux règles de détection, rassemblés pendant l'analyse.
final class ContentQueue {
    private(set) var files: [String] = []
    private(set) var containers: [URL] = []
    /// Programme lancé automatiquement → fichier de lancement (.plist) qui le démarre.
    var launchers: [String: (plist: URL, admin: Bool)] = [:]
    private var seen = Set<String>()

    /// Extensions qui peuvent contenir du code même sans être « exécutables ».
    static let codeExts: Set<String> = ["sh", "command", "tool", "bash", "zsh", "py", "pl", "rb", "scpt", "applescript", "js",
                                        "dylib", "so", "bundle", "plugin", "plist", "jar", "php", "osa", "jxa"]
    static let maxSize = 64_000_000

    static func eligible(ext: String, size: Int, executable: Bool) -> Bool {
        size > 0 && size <= maxSize && (executable || ext.isEmpty || codeExts.contains(ext))
    }

    func add(_ path: String) {
        if !path.isEmpty, seen.insert(path).inserted { files.append(path) }
    }

    func addContainer(_ u: URL) {
        if seen.insert(u.path).inserted { containers.append(u) }
    }
}

/// Détection par le contenu : le moteur YARA livré dans OptiMac compare chaque fichier à trois bases de règles
/// (XProtect d'Apple présent sur le Mac, règles Mac d'Elastic Security, règles propres à OptiMac).
/// Un malware connu est reconnu même renommé ou déplacé.
enum ContentScan {
    struct Match {
        let namespace: String
        let rule: String
        let path: String
    }

    static var engine: URL? {
        let u = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/yara")
        return FS.fm.isExecutableFile(atPath: u.path) ? u : nil
    }

    /// Règles téléchargées (mises à jour sans réinstaller OptiMac).
    static var rulesDir: URL {
        let u = FS.supportDir.appendingPathComponent("Regles")
        FS.ensureDir(u)
        return u
    }

    static let downloadable = ["elastic", "optimac"]
    private static let xprotect = ["/Library/Apple/System/Library/CoreServices/XProtect.bundle/Contents/Resources/XProtect.yara",
                                   "/System/Library/CoreServices/XProtect.bundle/Contents/Resources/XProtect.yara"]

    /// Bases utilisables, sous la forme attendue par le moteur (« nom:fichier »).
    /// Chaque fichier est essayé d'abord : une base que le moteur ne sait pas lire est écartée sans bloquer les autres.
    static func ruleSets() -> [String] {
        guard let exe = engine, let probe = Bundle.main.url(forResource: "signatures", withExtension: "json") else { return [] }
        func valid(_ u: URL) -> Bool {
            FS.exists(u) && Shell.run(exe.path, ["-w", u.path, probe.path], timeout: 60).ok
        }
        var sets: [String] = []
        if let xp = xprotect.map({ URL(fileURLWithPath: $0) }).first(where: valid) { sets.append("xp:" + xp.path) }
        for (ns, name) in [("el", "elastic"), ("om", "optimac")] {
            let candidates = [rulesDir.appendingPathComponent(name + ".yar"),
                              Bundle.main.url(forResource: name, withExtension: "yar", subdirectory: "rules")].compactMap { $0 }
            if let u = candidates.first(where: valid) { sets.append(ns + ":" + u.path) }
        }
        return sets
    }

    static func scan(_ files: [String], sets: [String], cancelled: () -> Bool, progress: ((Double) -> Void)? = nil) -> [Match] {
        guard let exe = engine, !sets.isEmpty, !files.isEmpty else { return [] }
        let list = FS.fm.temporaryDirectory.appendingPathComponent("optimac-liste-\(UUID().uuidString).txt")
        defer { try? FS.fm.removeItem(at: list) }
        var out: [Match] = []
        let step = 1500
        var i = 0
        while i < files.count {
            if cancelled() { break }
            let part = files[i..<min(i + step, files.count)].filter { !$0.contains("\n") }
            try? part.joined(separator: "\n").write(to: list, atomically: true, encoding: .utf8)
            let r = Shell.run(exe.path, ["-w", "-N", "-e", "-f", "-p", "4"] + sets + ["--scan-list", list.path], timeout: 900)
            for line in r.out.split(separator: "\n") {
                guard let sp = line.firstIndex(of: " "), let colon = line[..<sp].firstIndex(of: ":") else { continue }
                out.append(Match(namespace: String(line[..<colon]),
                                 rule: String(line[line.index(after: colon)..<sp]),
                                 path: String(line[line.index(after: sp)...])))
            }
            i += step
            progress?(Double(min(i, files.count)) / Double(files.count))
        }
        return out
    }

    private static let categories: [String: (String, Threat.Severity)] = [
        "trojan": ("Cheval de Troie", .high), "virus": ("Adware", .high), "backdoor": ("Porte dérobée", .high),
        "infostealer": ("Voleur de données", .high), "creddump": ("Vol de mots de passe", .high),
        "cryptominer": ("Mineur de cryptomonnaie", .high), "ransomware": ("Rançongiciel", .high),
        "rootkit": ("Programme espion caché", .high), "hacktool": ("Outil de piratage", .medium),
        "exploit": ("Outil d'attaque", .medium)
    ]

    private static let own: [String: (String, String)] = [
        "OM_Adware_Famille": ("Adware", "Ce programme porte la marque d'une famille de logiciels publicitaires connue."),
        "OM_Voleur_MotDePasse": ("Vol de mots de passe", "Ce programme affiche une fausse fenêtre macOS et teste le mot de passe du Mac."),
        "OM_Voleur_Donnees": ("Voleur de données", "Ce programme demande le mot de passe puis copie le trousseau, les navigateurs et les portefeuilles."),
        "OM_Lanceur_Cache": ("Script dangereux", "Ce script télécharge un programme masqué, retire la protection de macOS et le lance.")
    ]

    /// Texte affiché pour une règle : type de menace, explication, gravité.
    static func describe(_ m: Match) -> (type: String, detail: String, severity: Threat.Severity) {
        switch m.namespace {
        case "om":
            let d = own[m.rule] ?? ("Programme dangereux", "Contenu reconnu par les règles OptiMac.")
            return (d.0, d.1, .high)
        case "el":
            // Exemple : MacOS_Trojan_Genieo_5e0f8980
            var parts = m.rule.split(separator: "_").map(String.init)
            if parts.count > 3 { parts.removeLast() }
            let cat = parts.count > 1 ? categories[parts[1].lowercased()] : nil
            let family = parts.count > 2 ? parts[2...].joined(separator: " ") : ""
            let known = family.isEmpty || family.lowercased() == "generic" ? "Programme malveillant reconnu par son contenu." : "Contenu reconnu : famille « \(family) »."
            return (cat?.0 ?? "Malware", known, cat?.1 ?? .high)
        default:
            return ("Malware", "Reconnu par la base de protection d'Apple (XProtect, règle \(m.rule)).", .high)
        }
    }
}

/// Ouvre un installateur (.dmg, .iso, .pkg, .zip) dans un dossier temporaire pour en analyser le contenu.
/// Rien n'est lancé : l'image est montée en lecture seule, sans apparaître dans le Finder.
enum Containers {
    struct Opened {
        let dirs: [URL]
        let close: () -> Void
    }

    static let maxSize: [String: Int] = ["dmg": 800_000_000, "iso": 800_000_000, "pkg": 300_000_000, "mpkg": 300_000_000, "zip": 150_000_000]

    static func open(_ u: URL) -> Opened? {
        let ext = u.pathExtension.lowercased()
        let size = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard let limit = maxSize[ext], size > 0, size <= limit else { return nil }
        let root = FS.fm.temporaryDirectory.appendingPathComponent("optimac-analyse-\(UUID().uuidString)")
        FS.ensureDir(root)
        switch ext {
        case "dmg", "iso":
            // « yes » répond aux images qui affichent une licence avant de s'ouvrir.
            Shell.sh("yes | /usr/bin/hdiutil attach -nobrowse -readonly -noverify -noautoopen -mountroot \(Shell.quote(root.path)) \(Shell.quote(u.path))", timeout: 90)
            let volumes = FS.children(root)
            let close: () -> Void = {
                for v in volumes { Shell.run("/usr/bin/hdiutil", ["detach", v.path, "-force"], timeout: 30) }
                try? FS.fm.removeItem(at: root)
            }
            if volumes.isEmpty { close(); return nil }
            return Opened(dirs: volumes, close: close)
        case "pkg", "mpkg":
            Shell.run("/usr/sbin/pkgutil", ["--expand-full", u.path, root.appendingPathComponent("contenu").path], timeout: 180)
        default:
            Shell.run("/usr/bin/ditto", ["-x", "-k", u.path, root.appendingPathComponent("contenu").path], timeout: 180)
        }
        let close: () -> Void = { Shell.sh("chmod -R u+rwx \(Shell.quote(root.path)); rm -rf \(Shell.quote(root.path))", timeout: 60) }
        if FS.children(root).isEmpty { close(); return nil }
        return Opened(dirs: [root], close: close)
    }

    /// Fichiers à analyser et applications trouvés dans un installateur ouvert.
    static func contents(_ dirs: [URL]) -> (files: [String], apps: [URL], packages: [URL]) {
        var files: [String] = [], apps: [URL] = [], packages: [URL] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isExecutableKey, .fileSizeKey]
        for dir in dirs {
            guard let en = FS.fm.enumerator(at: dir, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else { continue }
            for case let f as URL in en {
                if en.level > 9 { en.skipDescendants(); continue }
                if files.count >= 6000 { break }
                guard let v = try? f.resourceValues(forKeys: Set(keys)) else { continue }
                let ext = f.pathExtension.lowercased()
                if v.isDirectory == true {
                    if ext == "app" { apps.append(f) }
                    continue
                }
                guard v.isRegularFile == true else { continue }
                if ext == "pkg" || ext == "mpkg" { packages.append(f) }
                if ContentQueue.eligible(ext: ext, size: v.fileSize ?? 0, executable: v.isExecutable == true) { files.append(f.path) }
            }
        }
        return (files, apps, packages)
    }
}
