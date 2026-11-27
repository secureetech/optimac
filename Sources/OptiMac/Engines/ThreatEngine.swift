import Foundation
import AppKit

struct Threat: Identifiable, Hashable {
    enum Severity: Int, Comparable {
        case check = 0, medium = 1, high = 2
        static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
        var label: String {
            switch self { case .high: return "Élevé"; case .medium: return "Moyen"; case .check: return "À vérifier" }
        }
    }
    enum Kind: String { case launchItem, app, profile, extensionItem, cron, hosts, process, file, proxy }

    let id: String
    let name: String
    let type: String
    let location: String
    let severity: Severity
    let kind: Kind
    let paths: [URL]
    let needsAdmin: Bool
    var detail: String = ""
}

struct QuarantineItem: Codable, Identifiable {
    let id: String
    let name: String
    let original: String
    let stored: String
    let date: Date
}

/// Analyse anti-malware pour Mac. Le contenu des fichiers est comparé aux bases de règles (voir ContentScan),
/// y compris à l'intérieur des installateurs (.dmg, .pkg, .zip). S'y ajoutent : éditeur et certificat révoqué,
/// site d'origine des téléchargements, programmes cachés ou non signés, scripts dangereux, empreintes connues,
/// agents de lancement, profils, extensions, tâches planifiées, fichier hosts, proxy et prise en main à distance.
/// Les logiciels SecureeTech et l'assistance SecureeTech sont en liste blanche (voir Whitelist).
enum ThreatEngine {
    static let adwarePatterns = [
        "mackeeper", "advanced mac cleaner", "advancedmaccleaner", "mac auto fixer", "macautofixer", "mac cleanup pro",
        "smart mac booster", "mac tonic", "mactonic", "mac booster", "macbooster", "mac mechanic", "mac speedup",
        "pirrit", "genieo", "shlayer", "bundlore", "adload", "vsearch", "searchmine", "search baron", "searchbaron",
        "weknow", "chumsearch", "spigot", "installcore", "crossrider", "mughthesec", "operatorsearch", "safefinder",
        "search marquis", "searchmarquis", "bing redirect", "akamaihd", "zako", "trovi", "conduit", "mindspark",
        "myshopcoupon", "shopper helper", "mac file opener", "mac.optimizer", "maccleanerpro", "launchhelper",
        "isearch", "searchpulse", "searchalgo", "chill tab", "chilltab", "spaceship", "tabsearch", "results-hub"
    ]

    /// Éditeurs (nom inscrit dans le certificat) de logiciels publicitaires et de faux optimiseurs.
    static let adwarePublishers = ["genieo innovation", "pcvark", "techyutils", "mindspark", "spigot, inc", "clientconnect", "crossrider"]

    /// Marques d'adwares reconnues dans l'adresse du site d'où un fichier a été téléchargé.
    static let adwareHosts = ["genieo", "installmac", "maxofferdeal", "pirrit", "bundlore", "mackeeper", "advancedmaccleaner",
                              "macautofixer", "searchmarquis", "searchbaron", "chumsearch"]

    static let remoteTools = [
        ("AnyDesk", "anydesk"), ("TeamViewer", "teamviewer"), ("RustDesk", "rustdesk"), ("UltraViewer", "ultraviewer"),
        ("Splashtop", "splashtop"), ("LogMeIn", "logmein"), ("ConnectWise / ScreenConnect", "screenconnect"),
        ("ConnectWise Control", "connectwise"), ("Zoho Assist", "zohoassist"), ("Supremo", "supremo"),
        ("AeroAdmin", "aeroadmin"), ("Ammyy Admin", "ammyy"), ("ISL Light", "isl light"), ("GoTo Resolve", "gotoresolve"),
        ("GoToAssist", "gotoassist"), ("Remote Utilities", "remote utilities"), ("Chrome Remote Desktop", "chromoting"),
        ("DWService", "dwagent"), ("HopToDesk", "hoptodesk"), ("Getscreen", "getscreen"), ("RemotePC", "remotepc"),
        ("Iperius Remote", "iperius"), ("BeAnywhere", "beanywhere"), ("NinjaOne", "ninjarmm"), ("Atera", "atera"),
        ("MeshCentral", "meshagent")
    ]

    private static var extraNames: [String] = []
    private static var extraPublishers: [String] = []

    static func isAdware(_ s: String) -> Bool {
        let l = s.lowercased()
        return adwarePatterns.contains { l.contains($0) } || extraNames.contains { l.contains($0) }
    }

    static func isAdwarePublisher(_ publisher: String) -> Bool {
        !publisher.isEmpty && (adwarePublishers + extraPublishers).contains { publisher.contains($0) }
    }

    /// Outil de prise en main à distance reconnu dans un nom, hors liste blanche SecureeTech.
    static func remoteTool(in text: String) -> String? {
        let l = text.lowercased()
        guard let tool = remoteTools.first(where: { l.contains($0.1) }) else { return nil }
        return Whitelist.contains(l) ? nil : tool.0
    }

    // MARK: Analyse

    private enum Zone { case loose, bundle, system }
    private struct Root { let label: String; let url: URL; let zone: Zone; let depth: Int? }

    private static func roots(full: Bool) -> [Root] {
        let h = FS.home
        var r = [
            Root(label: "Téléchargements", url: h.appendingPathComponent("Downloads"), zone: .loose, depth: full ? nil : 3),
            Root(label: "Bureau", url: h.appendingPathComponent("Desktop"), zone: .loose, depth: full ? nil : 3),
            Root(label: "Dossier partagé", url: URL(fileURLWithPath: "/Users/Shared"), zone: .loose, depth: full ? nil : 4),
            Root(label: "Fichiers temporaires", url: URL(fileURLWithPath: "/private/tmp"), zone: .loose, depth: 4),
            Root(label: "Fichiers temporaires", url: URL(fileURLWithPath: "/private/var/tmp"), zone: .loose, depth: 4),
            Root(label: "Données des applications", url: FS.lib("Application Support"), zone: .loose, depth: full ? 6 : 2),
            Root(label: "Applications", url: URL(fileURLWithPath: "/Applications"), zone: .bundle, depth: full ? nil : 4),
            Root(label: "Bibliothèque du Mac", url: URL(fileURLWithPath: "/Library/Application Support"), zone: .system, depth: full ? 5 : 3),
            Root(label: "Composants ajoutés au système", url: URL(fileURLWithPath: "/Library/Frameworks"), zone: .system, depth: 4),
            Root(label: "Modules internet", url: URL(fileURLWithPath: "/Library/Internet Plug-Ins"), zone: .system, depth: 4),
            Root(label: "Modules internet", url: FS.lib("Internet Plug-Ins"), zone: .system, depth: 4),
            Root(label: "Modules de script", url: URL(fileURLWithPath: "/Library/ScriptingAdditions"), zone: .system, depth: 4),
            Root(label: "Outils système ajoutés", url: URL(fileURLWithPath: "/Library/PrivilegedHelperTools"), zone: .system, depth: 2)
        ]
        if full {
            r += [
                Root(label: "Documents", url: h.appendingPathComponent("Documents"), zone: .loose, depth: 8),
                Root(label: "Applications de l'utilisateur", url: h.appendingPathComponent("Applications"), zone: .bundle, depth: nil),
                Root(label: "Bibliothèque de l'utilisateur", url: h.appendingPathComponent("Library"), zone: .system, depth: 5),
                Root(label: "Programmes ajoutés", url: URL(fileURLWithPath: "/usr/local"), zone: .system, depth: 5),
                Root(label: "Programmes ajoutés", url: URL(fileURLWithPath: "/opt"), zone: .system, depth: 5)
            ]
        }
        // Dossiers invisibles (nom commençant par un point) : les adwares y rangent leurs applications
        for parent in [h, h.appendingPathComponent("Library"), URL(fileURLWithPath: "/Library")] {
            for d in FS.children(parent) where d.lastPathComponent.hasPrefix(".") && FS.isDir(d) && !heavyHidden.contains(d.lastPathComponent) {
                r.append(Root(label: "Dossiers invisibles", url: d, zone: .loose, depth: full ? 7 : 4))
            }
        }
        return r.filter { FS.exists($0.url) }
    }

    /// Dossiers invisibles d'outils de développement : très volumineux, sans intérêt pour l'analyse.
    private static let heavyHidden: Set<String> = [".Trash", ".npm", ".nvm", ".cargo", ".rustup", ".pyenv", ".gradle", ".m2", ".cache",
                                                   ".docker", ".cocoapods", ".vscode", ".git", ".DocumentRevisions-V100", ".Spotlight-V100",
                                                   ".fseventsd", ".TemporaryItems"]

    /// Application rangée dans un dossier invisible : signalée même si son nom est banal (« ScreenSaver », « Helper »…).
    private static func hiddenApp(_ app: URL) -> Threat? {
        let parent = app.deletingLastPathComponent()
        guard parent.pathComponents.contains(where: { $0.hasPrefix(".") && $0.count > 1 }) else { return nil }
        let name = app.deletingPathExtension().lastPathComponent
        if Whitelist.contains(app.path) || (Bundle(url: app)?.bundleIdentifier ?? "").hasPrefix("com.apple.") { return nil }
        // Le dossier invisible part avec l'application quand il ne contient qu'elle
        let alone = parent.lastPathComponent.hasPrefix(".") && FS.children(parent).filter({ $0.lastPathComponent != ".DS_Store" }).count == 1
        let item = alone ? parent : app
        return Threat(id: item.path, name: name, type: "Application cachée", location: shortPath(app), severity: .high, kind: .app,
                      paths: [item], needsAdmin: needsAdmin(item),
                      detail: "Application rangée dans un dossier invisible : c'est ainsi que les logiciels publicitaires se cachent.")
    }

    static func scan(full: Bool, progress: ScanProgress, cancelled: @escaping () -> Bool) -> [Threat] {
        progress.set(local: 0, label: "Mise à jour de la base de signatures")
        Signatures.refresh()
        let sig = Signatures.load()
        extraNames = sig.names
        extraPublishers = sig.publishers
        let queue = ContentQueue()
        let ignored = Set(UserDefaults.standard.stringArray(forKey: "ignoredThreats") ?? [])

        var steps: [(String, () -> [Threat])] = [
            ("Agents de lancement", { launchItems(sig: sig, queue: queue, progress: progress) }),
            ("Applications installées", { apps(full: full, progress: progress, cancelled: cancelled) }),
            ("Processus actifs", { processes(queue: queue) }),
            ("Prise en main à distance", { remoteAccess() })
        ]
        for root in roots(full: full) {
            steps.append(("Analyse des fichiers : \(root.label)", { files(root, full: full, sig: sig, queue: queue, progress: progress, cancelled: cancelled) }))
        }
        steps += [
            ("Profils de configuration", { profiles() }),
            ("Extensions des navigateurs", { browserExtensions() }),
            ("Tâches planifiées", { cron() }),
            ("Fichier hosts", { hosts() }),
            ("Proxy internet", { proxy() })
        ]

        // La comparaison du contenu aux bases de règles compte pour le dernier quart de la jauge.
        var found: [Threat] = []
        for (i, s) in steps.enumerated() {
            if cancelled() { break }
            progress.set(local: 0.75 * Double(i) / Double(steps.count), label: s.0)
            found.append(contentsOf: s.1())
        }
        let confirmed = content(queue, full: full, sig: sig, progress: progress, cancelled: cancelled)
        progress.set(local: 1, label: "Terminé")
        // Une menace confirmée par son contenu passe avant le même fichier signalé sur un simple indice.
        let out = confirmed + found
        var seen = Set<String>()
        return out.filter { !ignored.contains($0.id) && seen.insert($0.id).inserted }
                  .sorted { $0.severity > $1.severity }
    }

    // MARK: Fichiers

    private static let skippedDirs: Set<String> = ["node_modules", ".git", "Caches", "Photos Library.photoslibrary", "Mail", "Messages",
                                                   "MobileSync", "CloudStorage", "Mobile Documents", ".Trash", "Quarantaine"]
    private static let scriptExts: Set<String> = ["sh", "command", "tool", "bash", "zsh", "py", "pl", "rb", "scpt", "applescript", "js"]
    private static let installerExts: Set<String> = ["dmg", "pkg", "mpkg", "zip", "iso"]
    private static let machMagics: Set<UInt32> = [0xFEEDFACE, 0xFEEDFACF, 0xCEFAEDFE, 0xCFFAEDFE, 0xCAFEBABE, 0xBEBAFECA]

    private static func files(_ root: Root, full: Bool, sig: Signatures, queue: ContentQueue, progress: ScanProgress, cancelled: () -> Bool) -> [Threat] {
        var out: [Threat] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isExecutableKey, .fileSizeKey]
        let keySet = Set(keys)
        guard let en = FS.fm.enumerator(at: root.url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else { return [] }
        var n = 0
        for case let u as URL in en {
            if let d = root.depth, en.level > d { en.skipDescendants(); continue }
            n += 1
            if n % 64 == 0 && cancelled() { break }
            guard let v = try? u.resourceValues(forKeys: keySet) else { continue }
            if v.isDirectory == true {
                if skippedDirs.contains(u.lastPathComponent) { en.skipDescendants(); continue }
                // Application posée hors du dossier Applications (Téléchargements, Bureau, dossier partagé…)
                if root.zone != .bundle, u.pathExtension == "app" {
                    // Application déjà signalée en entier : inutile d'examiner ses fichiers un par un
                    if let t = appThreat(u, verify: true, unsigned: false) ?? hiddenApp(u) { out.append(t); en.skipDescendants() }
                }
                continue
            }
            guard v.isRegularFile == true else { continue }
            progress.tick(u.path)
            if let t = inspect(u, v, zone: root.zone, full: full, sig: sig, queue: queue) { out.append(t) }
        }
        return out
    }

    private static func shortPath(_ u: URL) -> String { u.path.replacingOccurrences(of: FS.home.path, with: "~") }

    private static func needsAdmin(_ u: URL) -> Bool { !FS.fm.isWritableFile(atPath: u.deletingLastPathComponent().path) }

    private static func fileThreat(_ u: URL, _ name: String, _ sev: Threat.Severity, _ detail: String, type: String = "Fichier suspect") -> Threat {
        Threat(id: u.path, name: name, type: type, location: shortPath(u), severity: sev, kind: .file, paths: [u],
               needsAdmin: needsAdmin(u), detail: detail)
    }

    /// Site d'où un fichier a été téléchargé (macOS le garde en mémoire), s'il diffuse des logiciels publicitaires.
    private static func adwareOrigin(_ u: URL, sig: Signatures) -> String? {
        let attr = "com.apple.metadata:kMDItemWhereFroms"
        let n = getxattr(u.path, attr, nil, 0, 0, 0)
        guard n > 0 else { return nil }
        var data = Data(count: n)
        let got = data.withUnsafeMutableBytes { getxattr(u.path, attr, $0.baseAddress, n, 0, 0) }
        guard got > 0, let list = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String] else { return nil }
        for s in list {
            guard let host = URL(string: s)?.host?.lowercased() else { continue }
            if adwareHosts.contains(where: { host.contains($0) }) || sig.domains.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return host }
        }
        return nil
    }

    private static func inspect(_ u: URL, _ v: URLResourceValues, zone: Zone, full: Bool, sig: Signatures, queue: ContentQueue) -> Threat? {
        let name = u.lastPathComponent
        let lname = name.lowercased()
        let ext = u.pathExtension.lowercased()
        let size = v.fileSize ?? 0
        if Whitelist.contains(u.path) { return nil }
        if ContentQueue.eligible(ext: ext, size: size, executable: v.isExecutable == true) { queue.add(u.path) }

        // Installateurs téléchargés : leur contenu est ouvert et analysé à la fin (voir content)
        if zone == .loose, installerExts.contains(ext) {
            queue.addContainer(u)
            if isAdware(lname) {
                return fileThreat(u, name, .high, "Installateur d'un logiciel publicitaire ou d'un faux optimiseur connu.", type: "Installateur dangereux")
            }
            if lname.contains("flash") && (lname.contains("player") || lname.contains("install")) {
                return fileThreat(u, name, .high, "Flash Player n'existe plus depuis 2020 : ce fichier est un faux installateur.", type: "Faux installateur")
            }
            if let host = adwareOrigin(u, sig: sig) {
                return fileThreat(u, name, .high, "Téléchargé depuis « \(host) », un site qui diffuse des logiciels publicitaires.", type: "Installateur dangereux")
            }
            if !sig.hashes.isEmpty, size <= 300_000_000, let hash = Signatures.sha256(u), let known = sig.hashes[hash] {
                return fileThreat(u, name, .high, "Malware connu : \(known).", type: "Malware")
            }
            return nil
        }

        let isScriptExt = scriptExts.contains(ext)
        guard size > 0, size <= 60_000_000, v.isExecutable == true || isScriptExt else { return nil }
        guard let h = try? FileHandle(forReadingFrom: u) else { return nil }
        let head = (try? h.read(upToCount: 4)) ?? Data()
        var isMach = false
        if head.count == 4 {
            let magic = head.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            isMach = machMagics.contains(magic)
        }
        let isScript = isScriptExt || head.starts(with: [0x23, 0x21])
        guard isMach || isScript else { try? h.close(); return nil }
        let body = isScript ? ((try? h.read(upToCount: 256_000)) ?? Data()) : Data()
        try? h.close()

        // Empreinte connue
        if !sig.hashes.isEmpty, size <= 30_000_000, let hash = Signatures.sha256(u), let known = sig.hashes[hash] {
            return fileThreat(u, name, .high, "Malware connu : \(known).", type: "Malware")
        }

        // Programme caché (hors applications)
        if isMach, zone != .bundle, name.hasPrefix("."), name.count > 1 {
            return fileThreat(u, name, .high, "Programme caché : son nom commence par un point pour ne pas être vu.", type: "Programme caché")
        }
        guard zone == .loose else { return nil }

        if isScript {
            let text = String(decoding: head + body, as: UTF8.self).lowercased()
            if let r = sig.rules.first(where: { $0.matches(text) }) {
                return fileThreat(u, name, r.severity, r.detail, type: r.name)
            }
            return nil
        }

        // Programme (Mach-O) isolé, hors application : signature et site d'origine
        if u.path.contains(".app/Contents/") || u.path.contains(".framework/") { return nil }
        let s = signature(u.path)
        if s.revoked {
            return fileThreat(u, name, .high, "Apple a révoqué le certificat de l'éditeur de ce programme : il est considéré comme dangereux.", type: "Malware")
        }
        guard !s.signed else { return nil }
        if let host = adwareOrigin(u, sig: sig) {
            return fileThreat(u, name, .high, "Programme non signé téléchargé depuis « \(host) », un site qui diffuse des logiciels publicitaires.", type: "Adware")
        }
        let p = u.path
        if p.hasPrefix("/private/tmp/") || p.hasPrefix("/private/var/tmp/") || p.hasPrefix("/Users/Shared/") {
            return fileThreat(u, name, .medium, "Programme non signé déposé dans un dossier temporaire ou partagé.", type: "Programme non signé")
        }
        if full {
            return fileThreat(u, name, .check, "Programme sans signature d'un éditeur. Supprimez-le si vous ne savez pas d'où il vient.", type: "Programme non signé")
        }
        return nil
    }

    // MARK: Contenu des fichiers et des installateurs

    /// Élément à signaler pour un fichier reconnu : l'application entière s'il est dedans,
    /// l'agent de lancement s'il est démarré automatiquement, sinon le fichier lui-même.
    private static func target(of path: String, queue: ContentQueue) -> (url: URL, kind: Threat.Kind, paths: [URL], admin: Bool) {
        if let l = queue.launchers[path] {
            return (l.plist, .launchItem, [l.plist, URL(fileURLWithPath: path)], l.admin)
        }
        if let r = path.range(of: ".app/") {
            let app = URL(fileURLWithPath: String(path[..<r.lowerBound]) + ".app")
            return (app, .app, [app], needsAdmin(app))
        }
        let u = URL(fileURLWithPath: path)
        return (u, .file, [u], needsAdmin(u))
    }

    /// Compare le contenu des fichiers rassemblés aux bases de règles, puis ouvre les installateurs téléchargés.
    private static func content(_ queue: ContentQueue, full: Bool, sig: Signatures, progress: ScanProgress, cancelled: () -> Bool) -> [Threat] {
        let sets = ContentScan.ruleSets()
        guard !sets.isEmpty, !cancelled() else { return [] }
        var out: [Threat] = []
        var done = Set<String>()

        /// Les règles propres à OptiMac ne s'appliquent pas aux programmes d'un éditeur identifié
        /// (un antivirus contient lui aussi les noms des malwares qu'il recherche).
        func accepted(_ m: ContentScan.Match, signedPath: String) -> Bool {
            m.namespace != "om" || publisher(signedPath).isEmpty
        }

        progress.set(local: 0.75, label: "Comparaison aux bases de malwares connus")
        let matches = ContentScan.scan(queue.files, sets: sets, cancelled: cancelled) { f in
            progress.set(local: 0.75 + 0.15 * f)
        }
        for m in matches.sorted(by: { ($0.namespace == "om" ? 1 : 0) < ($1.namespace == "om" ? 1 : 0) }) {
            let t = target(of: m.path, queue: queue)
            guard !Whitelist.contains(t.url.path), !done.contains(t.url.path), accepted(m, signedPath: t.kind == .app ? t.url.path : m.path) else { continue }
            done.insert(t.url.path)
            let d = ContentScan.describe(m)
            let name = t.kind == .app ? t.url.deletingPathExtension().lastPathComponent : URL(fileURLWithPath: m.path).lastPathComponent
            out.append(Threat(id: t.url.path, name: name, type: d.type, location: shortPath(t.url), severity: d.severity,
                              kind: t.kind, paths: t.paths, needsAdmin: t.admin, detail: d.detail))
        }

        // Installateurs : les plus récents d'abord (analyse rapide : les 12 derniers)
        let recent = queue.containers.sorted { (FS.modDate($0) ?? .distantPast) > (FS.modDate($1) ?? .distantPast) }
        let chosen = Array(recent.prefix(full ? 150 : 12))
        for (i, file) in chosen.enumerated() {
            if cancelled() { break }
            progress.set(local: 0.9 + 0.1 * Double(i) / Double(chosen.count), label: "Ouverture des installateurs : \(file.lastPathComponent)")
            progress.tick(file.path)
            guard !done.contains(file.path), let opened = Containers.open(file) else { continue }
            var inside = Containers.contents(opened.dirs)
            // Paquets (.pkg) rangés dans une image disque : ouverts eux aussi
            var nested: [Containers.Opened] = []
            for pkg in inside.packages.prefix(3) {
                guard let o = Containers.open(pkg) else { continue }
                nested.append(o)
                let more = Containers.contents(o.dirs)
                inside.files += more.files
                inside.apps += more.apps
            }
            var why: (type: String, detail: String, severity: Threat.Severity)?
            if let app = inside.apps.lazy.compactMap({ appThreat($0, verify: true, unsigned: false) }).first {
                why = (type: "Installateur dangereux", detail: "Contient « \(app.name) » : \(app.detail.isEmpty ? app.type : app.detail)", severity: .high)
            } else if let m = ContentScan.scan(inside.files, sets: sets, cancelled: cancelled).first(where: { accepted($0, signedPath: $0.path) }) {
                let d = ContentScan.describe(m)
                why = (type: "Installateur dangereux", detail: "Contient un fichier dangereux (\(URL(fileURLWithPath: m.path).lastPathComponent)) — \(d.type) : \(d.detail)", severity: d.severity)
            }
            nested.forEach { $0.close() }
            opened.close()
            if let why {
                done.insert(file.path)
                out.append(fileThreat(file, file.lastPathComponent, why.severity, why.detail, type: why.type))
            }
        }
        return out
    }

    /// Analyse d'un seul dossier, sans interface : sert au contrôle automatique de la détection à la compilation.
    static func scanFolder(_ dir: URL) -> [Threat] {
        let sig = Signatures.load()
        let queue = ContentQueue()
        let progress = ScanProgress()
        let found = files(Root(label: "Test", url: dir, zone: .loose, depth: nil), full: true, sig: sig, queue: queue, progress: progress, cancelled: { false })
        return content(queue, full: true, sig: sig, progress: progress, cancelled: { false }) + found
    }

    // MARK: Agents et démons de lancement

    static var launchDirs: [(URL, Bool)] {
        [(FS.lib("LaunchAgents"), false),
         (URL(fileURLWithPath: "/Library/LaunchAgents"), true),
         (URL(fileURLWithPath: "/Library/LaunchDaemons"), true)]
    }

    static func launchProgram(_ plist: URL) -> (label: String, program: String) {
        guard let d = NSDictionary(contentsOf: plist) else { return (plist.deletingPathExtension().lastPathComponent, "") }
        let label = d["Label"] as? String ?? plist.deletingPathExtension().lastPathComponent
        let program = (d["Program"] as? String) ?? ((d["ProgramArguments"] as? [String])?.first ?? "")
        return (label, program)
    }

    private static func launchItems(sig: Signatures, queue: ContentQueue, progress: ScanProgress) -> [Threat] {
        var out: [Threat] = []
        for (dir, admin) in launchDirs {
            for plist in FS.children(dir) where plist.pathExtension == "plist" {
                progress.tick(plist.path)
                let (label, program) = launchProgram(plist)
                if label.hasPrefix("com.apple.") || Whitelist.contains(label, program, plist.lastPathComponent) { continue }
                let both = label + " " + program + " " + plist.lastPathComponent
                let command = ((NSDictionary(contentsOf: plist)?["ProgramArguments"] as? [String]) ?? []).joined(separator: " ").lowercased()
                let external = !program.isEmpty && FS.fm.fileExists(atPath: program) && !program.hasPrefix("/System")
                    && !program.hasPrefix("/usr/bin") && !program.hasPrefix("/usr/sbin") && !program.hasPrefix("/usr/libexec")
                    && !program.hasPrefix("/bin") && !program.hasPrefix("/sbin")
                if external {
                    // Le programme lancé est comparé aux bases de règles avec les autres fichiers
                    queue.add(program)
                    queue.launchers[program] = (plist, admin)
                }
                var sev: Threat.Severity?
                var why = ""
                if isAdware(both) {
                    sev = .high; why = "Logiciel publicitaire ou faux optimiseur connu"
                } else if let r = sig.rules.first(where: { $0.matches(command) }) {
                    sev = .high; why = r.name
                } else if program.hasPrefix("/tmp/") || program.hasPrefix("/private/tmp/") || program.hasPrefix("/Users/Shared/") {
                    sev = .high; why = "Programme lancé depuis un dossier temporaire"
                } else if program.split(separator: "/").contains(where: { $0.hasPrefix(".") && $0.count > 1 }) {
                    sev = .high; why = "Programme caché"
                } else if external {
                    let s = signature(program)
                    if s.revoked {
                        sev = .high; why = "Certificat de l'éditeur révoqué par Apple"
                    } else if !s.signed {
                        sev = .check; why = "Programme non signé lancé automatiquement"
                    } else if isAdwarePublisher(publisher(program)) {
                        sev = .high; why = "Programme d'un éditeur de logiciels publicitaires"
                    }
                }
                if let sev {
                    var paths = [plist]
                    if external, !program.hasPrefix("/usr") { paths.append(URL(fileURLWithPath: program)) }
                    out.append(Threat(id: plist.path, name: label, type: plist.path.contains("LaunchDaemons") ? "Démon système" : "Agent de lancement",
                                      location: plist.path.replacingOccurrences(of: FS.home.path, with: "~"),
                                      severity: sev, kind: .launchItem, paths: paths, needsAdmin: admin, detail: why))
                }
            }
        }
        return out
    }

    // MARK: Signature des programmes

    /// Vérification de la signature : absente, ou certificat de l'éditeur révoqué par Apple.
    static func signature(_ path: String) -> (signed: Bool, revoked: Bool) {
        let r = Shell.run("/usr/bin/codesign", ["-v", path], timeout: 30)
        return (!r.err.contains("not signed at all"), r.err.contains("CERT_REVOKED"))
    }

    /// Éditeur inscrit dans le certificat (en minuscules). Vide pour un programme non signé ou signé sans éditeur.
    static func publisher(_ path: String) -> String {
        let r = Shell.run("/usr/bin/codesign", ["-dvv", path], timeout: 20)
        for line in r.err.components(separatedBy: .newlines) where line.hasPrefix("Authority=") {
            return String(line.dropFirst("Authority=".count)).lowercased()
        }
        return ""
    }

    // MARK: Applications

    /// Application reconnue par son nom, son identifiant, son éditeur ou un certificat révoqué par Apple.
    /// `verify` contrôle le certificat (plus lent) ; `unsigned` signale aussi l'absence de signature.
    private static func appThreat(_ app: URL, verify: Bool, unsigned: Bool) -> Threat? {
        let name = app.deletingPathExtension().lastPathComponent
        let bid = Bundle(url: app)?.bundleIdentifier ?? ""
        if Whitelist.contains(name, bid) || bid.hasPrefix("com.apple.") { return nil }
        func make(_ type: String, _ sev: Threat.Severity, _ detail: String) -> Threat {
            Threat(id: app.path, name: name, type: type, location: shortPath(app), severity: sev, kind: .app, paths: [app],
                   needsAdmin: needsAdmin(app), detail: detail)
        }
        if isAdware(name + " " + bid) {
            return make("Faux optimiseur / adware", .high, "Logiciel connu pour afficher de fausses alertes ou de la publicité")
        }
        if isAdwarePublisher(publisher(app.path)) {
            return make("Adware", .high, "Application signée par un éditeur de logiciels publicitaires")
        }
        guard verify else { return nil }
        let s = signature(app.path)
        if s.revoked {
            return make("Malware", .high, "Apple a révoqué le certificat de l'éditeur de cette application : elle est considérée comme dangereuse")
        }
        if unsigned, !s.signed {
            return make("Application non signée", .check, "Aucun éditeur n'a signé cette application. Supprimez-la si vous ne savez pas d'où elle vient.")
        }
        return nil
    }

    /// Dossiers où les adwares déposent leurs fichiers sous leur propre nom.
    private static var adwareFolders: [URL] {
        [FS.lib("Application Support"), URL(fileURLWithPath: "/Library/Application Support"), URL(fileURLWithPath: "/Library/Frameworks"),
         FS.lib("Internet Plug-Ins"), URL(fileURLWithPath: "/Library/Internet Plug-Ins")]
    }

    private static func apps(full: Bool, progress: ScanProgress, cancelled: () -> Bool) -> [Threat] {
        var out: [Threat] = []
        for dir in [URL(fileURLWithPath: "/Applications"), FS.home.appendingPathComponent("Applications")] {
            for app in FS.children(dir) where app.pathExtension == "app" {
                if cancelled() { return out }
                progress.tick(app.path)
                if let t = appThreat(app, verify: full, unsigned: true) { out.append(t) }
            }
        }
        for dir in adwareFolders {
            for d in FS.children(dir) where isAdware(d.lastPathComponent) && !Whitelist.contains(d.lastPathComponent) {
                out.append(Threat(id: d.path, name: d.lastPathComponent, type: "Fichiers d'adware", location: shortPath(d),
                                  severity: .high, kind: .app, paths: [d], needsAdmin: needsAdmin(d)))
            }
        }
        return out
    }

    // MARK: Profils de configuration

    static func profileIdentifiers() -> [String] {
        let r = Shell.run("/usr/bin/profiles", ["-P"], timeout: 30)
        var ids: [String] = []
        for line in r.out.components(separatedBy: .newlines) {
            if let range = line.range(of: "profileIdentifier:") {
                let id = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if !id.isEmpty { ids.append(id) }
            }
        }
        return Array(Set(ids))
    }

    private static func profiles() -> [Threat] {
        profileIdentifiers().filter { !Whitelist.contains($0) }.map { id in
            let sus = isAdware(id) || id.lowercased().contains("search") || id.lowercased().contains("safari") || id.lowercased().contains("chrome")
            return Threat(id: "profile:" + id, name: id, type: "Profil de configuration", location: "Réglages Système › Profils",
                          severity: sus ? .high : .medium, kind: .profile, paths: [], needsAdmin: true,
                          detail: "Un profil peut imposer une page d'accueil, un moteur de recherche ou un proxy")
        }
    }

    // MARK: Extensions de navigateurs

    static func chromiumProfiles() -> [(browser: String, url: URL)] {
        var out: [(String, URL)] = []
        for (name, base) in [("Chrome", "Google/Chrome"), ("Edge", "Microsoft Edge"), ("Brave", "BraveSoftware/Brave-Browser"), ("Opera", "com.operasoftware.Opera")] {
            let root = FS.lib("Application Support/\(base)")
            for p in FS.children(root) where FS.exists(p.appendingPathComponent("Preferences")) {
                out.append((name, p))
            }
        }
        return out
    }

    private static func browserExtensions() -> [Threat] {
        var out: [Threat] = []
        for (browser, profile) in chromiumProfiles() {
            for ext in FS.children(profile.appendingPathComponent("Extensions")) where FS.isDir(ext) {
                guard let ver = FS.children(ext).first(where: FS.isDir),
                      let data = try? Data(contentsOf: ver.appendingPathComponent("manifest.json")),
                      let m = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
                let name = AppsEngine.resolveExtName(m["name"] as? String ?? ext.lastPathComponent, dir: ver)
                if Whitelist.contains(name) { continue }
                let overrides = m["chrome_settings_overrides"] != nil || (m["chrome_url_overrides"] as? [String: Any])?["newtab"] != nil
                if isAdware(name) || overrides {
                    out.append(Threat(id: ext.path, name: name, type: "Extension \(browser)",
                                      location: browser + " › Extensions", severity: isAdware(name) ? .high : .medium,
                                      kind: .extensionItem, paths: [ext], needsAdmin: false,
                                      detail: overrides ? "Modifie la page d'accueil, le nouvel onglet ou la recherche" : "Extension publicitaire connue"))
                }
            }
        }
        // Safari : anciennes extensions (.safariextz), puis extensions livrées dans des applications
        for ext in FS.children(FS.lib("Safari/Extensions")) where ext.pathExtension == "safariextz" {
            let name = ext.deletingPathExtension().lastPathComponent
            if Whitelist.contains(name) { continue }
            out.append(Threat(id: ext.path, name: name, type: "Extension Safari", location: "Safari › Extensions",
                              severity: isAdware(name) ? .high : .check, kind: .extensionItem, paths: [ext], needsAdmin: false,
                              detail: isAdware(name) ? "Extension publicitaire connue" : "Ancienne extension que Safari n'utilise plus : les adwares en laissent souvent derrière eux"))
        }
        for point in ["com.apple.Safari.extension", "com.apple.Safari.web-extension"] {
            let r = Shell.run("/usr/bin/pluginkit", ["-mAvvv", "-p", point], timeout: 20)
            for block in r.out.components(separatedBy: "\n\n") {
                func field(_ key: String) -> String {
                    for line in block.components(separatedBy: .newlines) {
                        if let range = line.range(of: key + " = ") { return String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces) }
                    }
                    return ""
                }
                let path = field("Path"), name = field("Display Name")
                guard !path.isEmpty, isAdware(name + " " + path), !Whitelist.contains(name, path) else { continue }
                let u = URL(fileURLWithPath: field("Parent Bundle").isEmpty ? path : field("Parent Bundle"))
                out.append(Threat(id: u.path, name: name.isEmpty ? u.lastPathComponent : name, type: "Extension Safari", location: shortPath(u),
                                  severity: .high, kind: .app, paths: [u], needsAdmin: needsAdmin(u), detail: "Extension publicitaire connue"))
            }
        }
        // Firefox : extensions publicitaires, ou ajoutées par un autre programme sans passer par Firefox
        for profile in FS.children(FS.lib("Application Support/Firefox/Profiles")) {
            guard let data = try? Data(contentsOf: profile.appendingPathComponent("extensions.json")),
                  let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let addons = j["addons"] as? [[String: Any]] else { continue }
            for a in addons where (a["type"] as? String) == "extension" && (a["location"] as? String) == "app-profile" {
                let name = ((a["defaultLocale"] as? [String: Any])?["name"] as? String) ?? (a["id"] as? String ?? "")
                guard let path = a["path"] as? String, !Whitelist.contains(name) else { continue }
                let foreign = (a["foreignInstall"] as? Bool) == true && (a["active"] as? Bool) == true
                guard isAdware(name) || foreign else { continue }
                out.append(Threat(id: path, name: name, type: "Extension Firefox", location: "Firefox › Extensions",
                                  severity: isAdware(name) ? .high : .check, kind: .extensionItem, paths: [URL(fileURLWithPath: path)], needsAdmin: false,
                                  detail: isAdware(name) ? "Extension publicitaire connue" : "Extension ajoutée par un autre programme, sans passer par Firefox"))
            }
        }
        return out
    }

    // MARK: Tâches planifiées, hosts, proxy, processus

    private static func cron() -> [Threat] {
        let r = Shell.run("/usr/bin/crontab", ["-l"], timeout: 10)
        let lines = r.out.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("#") }
        guard !lines.isEmpty else { return [] }
        return [Threat(id: "cron", name: "\(lines.count) tâche(s) planifiée(s)", type: "Tâche planifiée (cron)",
                       location: "crontab", severity: lines.contains(where: isAdware) ? .high : .check, kind: .cron,
                       paths: [], needsAdmin: false, detail: lines.prefix(2).joined(separator: " · "))]
    }

    private static func hosts() -> [Threat] {
        guard let s = try? String(contentsOfFile: "/etc/hosts", encoding: .utf8) else { return [] }
        let suspicious = s.components(separatedBy: .newlines).filter { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, !t.hasPrefix("#") else { return false }
            let l = t.lowercased()
            if l.contains("localhost") || l.contains("broadcasthost") { return false }
            return ["apple.com", "google.", "bing.com", "microsoft.com", "icloud.com", "secureetech", "bank", "paypal", "update"].contains { l.contains($0) }
        }
        guard !suspicious.isEmpty else { return [] }
        return [Threat(id: "hosts", name: "Fichier hosts modifié", type: "Redirection de sites",
                       location: "/etc/hosts", severity: .high, kind: .hosts, paths: [], needsAdmin: true,
                       detail: suspicious.prefix(2).joined(separator: " · "))]
    }

    /// Un proxy actif fait passer toute la navigation par un autre ordinateur.
    private static func proxy() -> [Threat] {
        let r = Shell.run("/usr/sbin/scutil", ["--proxy"], timeout: 10)
        var on: [String] = []
        var server = ""
        for line in r.out.components(separatedBy: .newlines) {
            let parts = line.components(separatedBy: " : ")
            guard parts.count == 2 else { continue }
            let k = parts[0].trimmingCharacters(in: .whitespaces), val = parts[1].trimmingCharacters(in: .whitespaces)
            if ["HTTPEnable", "HTTPSEnable", "SOCKSEnable", "ProxyAutoConfigEnable"].contains(k), val == "1" { on.append(k) }
            if ["HTTPProxy", "HTTPSProxy", "SOCKSProxy", "ProxyAutoConfigURLString"].contains(k), server.isEmpty { server = val }
        }
        guard !on.isEmpty else { return [] }
        let local = server.hasPrefix("127.") || server.contains("localhost")
        return [Threat(id: "proxy", name: "Proxy internet actif", type: "Navigation détournée",
                       location: server.isEmpty ? "Réglages réseau" : server, severity: local ? .high : .check, kind: .proxy,
                       paths: [], needsAdmin: true,
                       detail: "Toute la navigation passe par un intermédiaire. Normal en entreprise, anormal chez un particulier.")]
    }

    private static func processes(queue: ContentQueue) -> [Threat] {
        let r = Shell.run("/bin/ps", ["-axo", "pid=,comm="], timeout: 15)
        var out: [Threat] = []
        for line in r.out.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard let sp = t.firstIndex(of: " ") else { continue }
            let path = String(t[sp...]).trimmingCharacters(in: .whitespaces)
            if Whitelist.contains(path) { continue }
            // Les programmes en cours d'exécution (hors macOS) sont comparés aux bases de règles
            if path.hasPrefix("/"), !path.hasPrefix("/System/"), !path.hasPrefix("/usr/"), !path.hasPrefix("/bin/"),
               !path.hasPrefix("/sbin/"), !path.hasPrefix("/Library/Apple/") { queue.add(path) }
            if isAdware(path) || path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/") {
                out.append(Threat(id: "proc:" + path, name: URL(fileURLWithPath: path).lastPathComponent, type: "Processus suspect",
                                  location: path, severity: .high, kind: .process, paths: [URL(fileURLWithPath: path)], needsAdmin: false))
            }
        }
        return out
    }

    private static func remoteAccess() -> [Threat] {
        var out: [Threat] = []
        let apps = FS.children(URL(fileURLWithPath: "/Applications")) + FS.children(FS.home.appendingPathComponent("Applications"))
        for app in apps where app.pathExtension == "app" {
            let bid = Bundle(url: app)?.bundleIdentifier ?? ""
            if let tool = remoteTool(in: app.deletingPathExtension().lastPathComponent + " " + bid) {
                out.append(Threat(id: app.path, name: tool, type: "Prise en main à distance", location: app.path,
                                  severity: .check, kind: .app, paths: [app], needsAdmin: false,
                                  detail: "Permet de contrôler ce Mac à distance. Supprimez-le si vous ne l'avez pas installé vous-même."))
            }
        }
        // Agent MeshCentral relié à un autre serveur que celui de SecureeTech
        if !Whitelist.meshIsSecureeTech {
            for dir in Whitelist.meshDirs where FS.exists(URL(fileURLWithPath: dir)) && !dir.lowercased().contains("secureetech") {
                out.append(Threat(id: dir, name: "MeshCentral (serveur inconnu)", type: "Prise en main à distance", location: dir,
                                  severity: .medium, kind: .app, paths: [URL(fileURLWithPath: dir)], needsAdmin: true,
                                  detail: "Agent de prise en main relié à un serveur qui n'est pas celui de SecureeTech."))
            }
        }
        return out
    }

    // MARK: Actions

    static var quarantineDir: URL {
        let u = FS.supportDir.appendingPathComponent("Quarantaine")
        FS.ensureDir(u)
        return u
    }
    static var quarantineIndex: URL { quarantineDir.appendingPathComponent("index.json") }

    static func loadQuarantine() -> [QuarantineItem] {
        guard let d = try? Data(contentsOf: quarantineIndex) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([QuarantineItem].self, from: d)) ?? []
    }

    static func saveQuarantine(_ items: [QuarantineItem]) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let d = try? enc.encode(items) { try? d.write(to: quarantineIndex, options: .atomic) }
    }

    /// Neutralise puis met en quarantaine (restaurable) ou supprime les menaces.
    static func remove(_ threats: [Threat], quarantine: Bool) -> Int {
        var adminCmds: [String] = []
        var done = 0
        var q = loadQuarantine()
        let uid = getuid()
        for t in threats {
            switch t.kind {
            case .profile:
                let id = String(t.id.dropFirst("profile:".count))
                adminCmds.append("/usr/bin/profiles -R -p \(Shell.quote(id))")
                done += 1
            case .cron:
                if quarantine {
                    let r = Shell.run("/usr/bin/crontab", ["-l"])
                    try? r.out.write(to: quarantineDir.appendingPathComponent("crontab-\(Int(Date().timeIntervalSince1970)).txt"), atomically: true, encoding: .utf8)
                }
                Shell.run("/usr/bin/crontab", ["-r"])
                done += 1
            case .hosts:
                adminCmds.append("cp /etc/hosts /etc/hosts.optimac-sauvegarde")
                adminCmds.append("grep -vE 'apple\\.com|google\\.|bing\\.com|microsoft\\.com|icloud\\.com|secureetech|bank|paypal|update' /etc/hosts.optimac-sauvegarde > /etc/hosts")
                adminCmds.append("dscacheutil -flushcache; killall -HUP mDNSResponder")
                done += 1
            case .proxy:
                let services = Shell.run("/usr/sbin/networksetup", ["-listallnetworkservices"], timeout: 10).out
                    .components(separatedBy: .newlines).dropFirst().filter { !$0.isEmpty && !$0.hasPrefix("*") }
                for svc in services {
                    for flag in ["-setwebproxystate", "-setsecurewebproxystate", "-setsocksfirewallproxystate", "-setautoproxystate"] {
                        adminCmds.append("/usr/sbin/networksetup \(flag) \(Shell.quote(svc)) off")
                    }
                }
                done += 1
            case .process:
                for p in t.paths { Shell.run("/usr/bin/pkill", ["-9", "-f", p.path]) }
                done += 1
            default:
                if t.kind == .launchItem, let plist = t.paths.first {
                    if t.needsAdmin {
                        adminCmds.append("launchctl bootout system \(Shell.quote(plist.path))")
                    } else {
                        Shell.run("/bin/launchctl", ["bootout", "gui/\(uid)", plist.path])
                    }
                }
                for p in t.paths {
                    for app in NSWorkspace.shared.runningApplications where app.bundleURL == p || app.executableURL == p {
                        app.forceTerminate()
                    }
                    Shell.run("/usr/bin/pkill", ["-9", "-f", p.path])
                    if quarantine {
                        let dest = quarantineDir.appendingPathComponent(UUID().uuidString + "-" + p.lastPathComponent)
                        var moved = (try? FS.fm.moveItem(at: p, to: dest)) != nil
                        if !moved && (t.needsAdmin || !FS.fm.isWritableFile(atPath: p.deletingLastPathComponent().path)) {
                            adminCmds.append("mv \(Shell.quote(p.path)) \(Shell.quote(dest.path)); chown -R \(uid) \(Shell.quote(dest.path))")
                            moved = true
                        }
                        if moved {
                            q.append(QuarantineItem(id: UUID().uuidString, name: t.name, original: p.path, stored: dest.path, date: Date()))
                        }
                    } else if FS.remove(p) == 0 && FS.exists(p) {
                        adminCmds.append("chflags -R nouchg,noschg \(Shell.quote(p.path)); rm -rf \(Shell.quote(p.path))")
                    }
                }
                done += 1
            }
        }
        if !adminCmds.isEmpty {
            Shell.admin(adminCmds, prompt: "OptiMac doit supprimer des éléments dangereux protégés par macOS.")
        }
        saveQuarantine(q)
        return done
    }

    static func restore(_ item: QuarantineItem) {
        let src = URL(fileURLWithPath: item.stored), dst = URL(fileURLWithPath: item.original)
        if (try? FS.fm.moveItem(at: src, to: dst)) == nil {
            Shell.admin(["mv \(Shell.quote(src.path)) \(Shell.quote(dst.path))"])
        }
        saveQuarantine(loadQuarantine().filter { $0.id != item.id })
    }

    static func purge(_ item: QuarantineItem) {
        FS.remove(URL(fileURLWithPath: item.stored))
        saveQuarantine(loadQuarantine().filter { $0.id != item.id })
    }

    static func ignore(_ ids: [String]) {
        var s = Set(UserDefaults.standard.stringArray(forKey: "ignoredThreats") ?? [])
        ids.forEach { s.insert($0) }
        UserDefaults.standard.set(Array(s), forKey: "ignoredThreats")
    }

    static func clearIgnored() { UserDefaults.standard.removeObject(forKey: "ignoredThreats") }
}
