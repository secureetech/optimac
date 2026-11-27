import Foundation
import AppKit

struct AppItem: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let name: String
    let bundleID: String
    let version: String
    var size: Int64
    let isAppStore: Bool
    let feedURL: String?
    var lastUsed: Date?
    var runningInMenuBar: Bool = false
    var update: String?
    var updateLink: URL?
    static func == (a: AppItem, b: AppItem) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Leftover: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let size: Int64
    let needsAdmin: Bool
}

struct ExtensionItem: Identifiable, Hashable {
    let id: String
    let name: String
    let browser: String
    let path: URL?
    let pluginID: String?
    /// Motif d'alerte (extension publicitaire, fausse extension de recherche…), ou nil.
    var warning: String? = nil
    /// Fausse extension de recherche ou extension publicitaire : à supprimer, et non simple réglage à vérifier.
    var fake: Bool = false
}

/// Extension Firefox installée : nom affiché par Firefox, fichier, contenu de son manifeste.
struct FirefoxAddon {
    let name: String
    let path: URL
    let manifest: [String: Any]
    /// Ajoutée par un autre programme, sans passer par Firefox.
    let foreign: Bool
}

/// Applications : liste, désinstallation complète (avec les restes), suppression forcée
/// des logiciels récalcitrants (y compris ceux affichés près de l'horloge), mises à jour, extensions.
enum AppsEngine {
    /// Application qu'on ne peut pas retirer : protégée par macOS (Safari et les applications du système).
    private static func isSystemProtected(_ app: URL, _ bid: String) -> Bool {
        if bid == "com.apple.Safari" || app.resolvingSymlinksInPath().path.hasPrefix("/System/") { return true }
        var st = stat()
        return lstat(app.path, &st) == 0 && (st.st_flags & UInt32(SF_RESTRICTED)) != 0
    }

    static func list() -> [AppItem] {
        var out: [AppItem] = []
        let menuBarIDs = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .accessory }.compactMap { $0.bundleIdentifier })
        // Dossier Applications, ses sous-dossiers (Utilitaires, suites de logiciels) et celui de l'utilisateur
        let main = URL(fileURLWithPath: "/Applications")
        let folders = FS.children(main, includeHidden: false).filter { $0.pathExtension != "app" && FS.isDir($0) }
        for dir in [main, FS.home.appendingPathComponent("Applications")] + folders {
            for app in FS.children(dir, includeHidden: false) where app.pathExtension == "app" {
                guard let b = Bundle(url: app) else { continue }
                let bid = b.bundleIdentifier ?? ""
                if bid == Bundle.main.bundleIdentifier { continue }
                // Applications d'Apple : celles qui se désinstallent sont listées (iMovie, GarageBand, iPhoto, iDVD…)
                if bid.hasPrefix("com.apple."), isSystemProtected(app, bid) { continue }
                // Liste blanche : les logiciels SecureeTech et l'assistance ne se désinstallent pas depuis OptiMac.
                if Whitelist.contains(app.lastPathComponent, bid) { continue }
                let info = b.infoDictionary ?? [:]
                let ver = info["CFBundleShortVersionString"] as? String ?? info["CFBundleVersion"] as? String ?? ""
                let mas = FS.exists(app.appendingPathComponent("Contents/_MASReceipt/receipt"))
                let last = (try? app.resourceValues(forKeys: [.contentAccessDateKey]))?.contentAccessDate
                out.append(AppItem(url: app, name: app.deletingPathExtension().lastPathComponent, bundleID: bid, version: ver,
                                   size: 0, isAppStore: mas, feedURL: info["SUFeedURL"] as? String, lastUsed: last,
                                   runningInMenuBar: menuBarIDs.contains(bid)))
            }
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Calcule les tailles et classe les applications de la plus grosse à la plus petite.
    static func withSizes(_ apps: [AppItem]) -> [AppItem] {
        apps.map { var a = $0; a.size = FS.size(of: a.url); return a }.sorted { $0.size > $1.size }
    }

    // MARK: Restes laissés dans la Bibliothèque

    static func leftovers(for app: AppItem) -> [Leftover] {
        let bid = app.bundleID.lowercased()
        let name = app.name.lowercased().replacingOccurrences(of: " ", with: "")
        let userDirs = ["Application Support", "Caches", "Preferences", "Containers", "Group Containers", "Saved Application State",
                        "Logs", "HTTPStorages", "WebKit", "LaunchAgents", "Cookies", "Application Scripts"].map { FS.lib($0) }
        let sysDirs = ["/Library/Application Support", "/Library/Caches", "/Library/Preferences", "/Library/LaunchAgents",
                       "/Library/LaunchDaemons", "/Library/PrivilegedHelperTools", "/Library/Logs"].map { URL(fileURLWithPath: $0) }
        var out: [Leftover] = []
        func matches(_ u: URL) -> Bool {
            let n = u.lastPathComponent.lowercased()
            let compact = n.replacingOccurrences(of: " ", with: "")
            if !bid.isEmpty && n.contains(bid) { return true }
            if name.count >= 4 && (compact == name || compact.hasPrefix(name + ".") || compact.hasPrefix(name + "-")) { return true }
            if u.pathExtension == "plist", u.path.contains("Launch") {
                let (label, program) = ThreatEngine.launchProgram(u)
                if program.hasPrefix(app.url.path) { return true }
                if !bid.isEmpty && label.lowercased().contains(bid) { return true }
            }
            return false
        }
        for d in userDirs {
            for c in FS.children(d) where matches(c) { out.append(Leftover(url: c, size: FS.size(of: c), needsAdmin: false)) }
        }
        for d in sysDirs {
            for c in FS.children(d) where matches(c) { out.append(Leftover(url: c, size: FS.size(of: c), needsAdmin: true)) }
        }
        return out
    }

    /// Désinstallation d'une application. En mode forcé : fermeture de force (même dans la barre des menus),
    /// arrêt des agents qui la relancent, retrait des éléments d'ouverture, suppression des
    /// fichiers protégés avec le mot de passe administrateur.
    /// Les commandes qui demandent le mot de passe sont ajoutées à `admin` (exécutées ensuite en une fois).
    private static func remove(_ app: AppItem, leftovers: [Leftover], force: Bool, admin: inout [String]) -> Bool {
        let uid = getuid()

        // 1. Fermer l'application et tout ce qui vient de son dossier
        for r in NSWorkspace.shared.runningApplications where r.bundleIdentifier == app.bundleID || (r.bundleURL?.path.hasPrefix(app.url.path) ?? false) {
            if force { r.forceTerminate() } else { r.terminate() }
        }
        if force {
            Shell.run("/usr/bin/pkill", ["-9", "-f", app.url.path])
            if !app.bundleID.isEmpty { Shell.run("/usr/bin/pkill", ["-9", "-f", app.bundleID]) }
        }

        // 2. Agents de lancement qui la relancent
        for l in leftovers where l.url.pathExtension == "plist" && l.url.path.contains("Launch") {
            if l.needsAdmin {
                admin.append("launchctl bootout system \(Shell.quote(l.url.path))")
            } else {
                Shell.run("/bin/launchctl", ["bootout", "gui/\(uid)", l.url.path])
            }
        }
        if force && !app.bundleID.isEmpty {
            Shell.run("/bin/launchctl", ["remove", app.bundleID])
        }

        // 3. Élément d'ouverture (ouverture à la connexion)
        let escaped = app.name.replacingOccurrences(of: "\"", with: "")
        Shell.run("/usr/bin/osascript", ["-e", "tell application \"System Events\" to delete (every login item whose name is \"\(escaped)\")"], timeout: 10)

        // 4. Fichiers
        var ok = true
        for target in [app.url] + leftovers.map(\.url) {
            if !FS.exists(target) { continue }
            let isApp = target == app.url
            let moved = isApp ? FS.trash(target) : (FS.remove(target) > 0 || !FS.exists(target))
            if !moved {
                if force || leftovers.first(where: { $0.url == target })?.needsAdmin == true || isApp {
                    admin.append("chflags -R nouchg,noschg \(Shell.quote(target.path)); rm -rf \(Shell.quote(target.path))")
                } else {
                    ok = false
                }
            }
        }
        return ok
    }

    /// Désinstalle une ou plusieurs applications : un seul mot de passe pour toute la sélection.
    /// Renvoie les applications réellement supprimées, et parmi elles celles dont macOS a gardé des données
    /// (dossiers protégés, supprimables seulement avec l'« Accès complet au disque »).
    static func uninstall(_ apps: [AppItem], force: Bool, each: (AppItem) -> Void = { _ in }) -> (removed: [AppItem], leftovers: [AppItem]) {
        var admin: [String] = []
        var clean = Set<String>()
        for app in apps {
            each(app)
            if remove(app, leftovers: leftovers(for: app), force: force, admin: &admin) { clean.insert(app.id) }
        }
        if !admin.isEmpty {
            let what = apps.count == 1 ? "« \(apps[0].name) »" : "\(apps.count) applications"
            Shell.admin(admin, prompt: "OptiMac doit supprimer \(what) et leurs fichiers protégés.")
        }
        let removed = apps.filter { !FS.exists($0.url) }
        return (removed, removed.filter { !clean.contains($0.id) })
    }

    // MARK: Applications dans la barre des menus (près de l'horloge)

    struct MenuBarApp: Identifiable {
        var id: Int32 { pid }
        let pid: Int32
        let name: String
        let bundleID: String
        let url: URL?
        let icon: NSImage?
    }

    static func menuBarApps() -> [MenuBarApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .accessory && !($0.bundleIdentifier ?? "").hasPrefix("com.apple.") && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .map { MenuBarApp(pid: $0.processIdentifier, name: $0.localizedName ?? "Application", bundleID: $0.bundleIdentifier ?? "",
                              url: $0.bundleURL, icon: $0.icon) }
            .sorted { $0.name < $1.name }
    }

    // MARK: Mises à jour

    static func checkUpdates(_ apps: [AppItem]) async -> [AppItem] {
        var out = apps
        for i in out.indices {
            let a = out[i]
            if a.isAppStore, !a.bundleID.isEmpty,
               let u = URL(string: "https://itunes.apple.com/lookup?bundleId=\(a.bundleID)&country=fr"),
               let j = await HTTP.json(from: u),
               let r = (j["results"] as? [[String: Any]])?.first,
               let v = r["version"] as? String, isNewer(v, than: a.version) {
                out[i].update = v
                if let tid = r["trackId"] as? Int { out[i].updateLink = URL(string: "macappstore://apps.apple.com/app/id\(tid)") }
            } else if let feed = a.feedURL, let u = URL(string: feed) {
                let (data, code, _) = await HTTP.data(from: u, timeout: 15)
                if code == 200, let data, let res = SparkleFeed.latest(data), isNewer(res.0, than: a.version) {
                    out[i].update = res.0
                    out[i].updateLink = res.1
                }
            }
        }
        return out
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let pb = b.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Extensions

    static func resolveExtName(_ raw: String, dir: URL) -> String {
        guard raw.hasPrefix("__MSG_") else { return raw }
        let key = raw.replacingOccurrences(of: "__MSG_", with: "").replacingOccurrences(of: "__", with: "").lowercased()
        for loc in ["fr", "en", "en_US"] {
            let f = dir.appendingPathComponent("_locales/\(loc)/messages.json")
            if let d = try? Data(contentsOf: f), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                for (k, v) in j where k.lowercased() == key {
                    if let m = (v as? [String: Any])?["message"] as? String { return m }
                }
            }
        }
        return raw
    }

    /// Moteurs de recherche choisis volontairement : leurs extensions ne sont pas de fausses extensions de recherche.
    private static let knownSearch = ["duckduckgo", "ecosia", "qwant", "startpage", "lilo", "kagi", "brave"]

    /// Motif d'alerte d'une extension de navigateur, ou nil si rien d'anormal.
    /// `fake` : fausse extension de recherche ou extension publicitaire (à supprimer), et non simple changement de réglage.
    static func extensionWarning(name: String, manifest: [String: Any]) -> (text: String, fake: Bool)? {
        if ThreatEngine.isAdware(name) { return ("Extension publicitaire connue", true) }
        let overrides = manifest["chrome_settings_overrides"] != nil || (manifest["chrome_url_overrides"] as? [String: Any])?["newtab"] != nil
        guard overrides else { return nil }
        let l = name.lowercased()
        let fake = l.contains("search") && !knownSearch.contains(where: { l.contains($0) })
        return (fake ? "Fausse extension de recherche : elle détourne vos recherches et votre page d'accueil"
                     : "Change la recherche, la page d'accueil ou le nouvel onglet", fake)
    }

    static func firefoxAddons() -> [FirefoxAddon] {
        var out: [FirefoxAddon] = []
        for profile in FS.children(FS.lib("Application Support/Firefox/Profiles")) {
            var names: [String: String] = [:]
            var foreign = Set<String>()
            if let data = try? Data(contentsOf: profile.appendingPathComponent("extensions.json")),
               let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let addons = j["addons"] as? [[String: Any]] {
                for a in addons {
                    guard let id = a["id"] as? String else { continue }
                    if let n = (a["defaultLocale"] as? [String: Any])?["name"] as? String { names[id] = n }
                    if (a["foreignInstall"] as? Bool) == true { foreign.insert(id) }
                }
            }
            for x in FS.children(profile.appendingPathComponent("extensions")) where x.pathExtension == "xpi" {
                let id = x.deletingPathExtension().lastPathComponent
                // Le manifeste est lu dans le fichier de l'extension (archive .xpi)
                let raw = Shell.run("/usr/bin/unzip", ["-p", x.path, "manifest.json"], timeout: 15).out
                let m = ((try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]) ?? [:]
                let own = (m["name"] as? String).flatMap { $0.hasPrefix("__MSG_") ? nil : $0 }
                out.append(FirefoxAddon(name: names[id] ?? own ?? id, path: x, manifest: m, foreign: foreign.contains(id)))
            }
        }
        return out
    }

    /// Extensions installées ; celles qui posent problème sont placées en tête.
    static func extensions() -> [ExtensionItem] {
        var out = safariExtensions()
        // Chrome, Edge, Brave
        for (browser, profile) in ThreatEngine.chromiumProfiles() {
            for ext in FS.children(profile.appendingPathComponent("Extensions")) where FS.isDir(ext) {
                guard let ver = FS.children(ext).first(where: FS.isDir),
                      let d = try? Data(contentsOf: ver.appendingPathComponent("manifest.json")),
                      let m = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { continue }
                let n = resolveExtName(m["name"] as? String ?? ext.lastPathComponent, dir: ver)
                if ext.lastPathComponent == "nmmhkkegccagdldgiimedpiccmgmieda" || ext.lastPathComponent == "ghbmnnjooekpmoecnnnilnnbdlolhkhi" { continue }
                let w = extensionWarning(name: n, manifest: m)
                out.append(ExtensionItem(id: ext.path, name: n, browser: browser, path: ext, pluginID: nil, warning: w?.text, fake: w?.fake ?? false))
            }
        }
        // Firefox
        for a in firefoxAddons() {
            let w = extensionWarning(name: a.name, manifest: a.manifest)
            out.append(ExtensionItem(id: a.path.path, name: a.name, browser: "Firefox", path: a.path, pluginID: nil, warning: w?.text, fake: w?.fake ?? false))
        }
        // Modules des Réglages Système
        for d in [FS.lib("PreferencePanes"), URL(fileURLWithPath: "/Library/PreferencePanes")] {
            for x in FS.children(d) where x.pathExtension == "prefPane" {
                out.append(ExtensionItem(id: x.path, name: x.deletingPathExtension().lastPathComponent, browser: "Réglages Système", path: x, pluginID: nil))
            }
        }
        return out.filter { $0.warning != nil } + out.filter { $0.warning == nil }
    }


    /// Extensions de Safari (livrées dans des applications). Le manifeste des extensions web est lu pour repérer
    /// celles qui détournent la recherche.
    static func safariExtensions() -> [ExtensionItem] {
        var out: [ExtensionItem] = []
        for kind in ["com.apple.Safari.web-extension", "com.apple.Safari.extension", "com.apple.Safari.content-blocker"] {
            let r = Shell.run("/usr/bin/pluginkit", ["-mAvvv", "-p", kind], timeout: 20)
            var currentID: String?
            for line in r.out.components(separatedBy: .newlines) {
                let t = line.trimmingCharacters(in: .whitespaces)
                if let open = t.firstIndex(of: "("), !t.hasPrefix("Path"), !t.contains(" = ") {
                    currentID = String(t[..<open]).trimmingCharacters(in: CharacterSet(charactersIn: "+-!= "))
                } else if t.hasPrefix("Path = "), let id = currentID {
                    let p = URL(fileURLWithPath: String(t.dropFirst(7)))
                    if p.path.hasPrefix("/System") || p.path.contains("/Safari.app/") { continue }
                    let res = p.appendingPathComponent("Contents/Resources")
                    let m = (try? Data(contentsOf: res.appendingPathComponent("manifest.json")))
                        .flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
                    let shown = (m["name"] as? String).map { resolveExtName($0, dir: res) }.flatMap { $0.hasPrefix("__MSG_") ? nil : $0 }
                    let name = shown ?? p.deletingPathExtension().lastPathComponent
                    let w = extensionWarning(name: name, manifest: m)
                    out.append(ExtensionItem(id: "safari:" + id, name: name, browser: "Safari", path: p, pluginID: id,
                                             warning: w?.text, fake: w?.fake ?? false))
                }
            }
        }
        return out
    }

    static func removeExtension(_ e: ExtensionItem) {
        if let id = e.pluginID {
            Shell.run("/usr/bin/pluginkit", ["-e", "ignore", "-i", id])
            // Fausse extension Safari : l'application qui l'apporte est supprimée avec elle
            if e.fake, let p = e.path?.path, let r = p.range(of: ".app/") {
                let app = URL(fileURLWithPath: String(p[..<r.lowerBound]) + ".app")
                if !Whitelist.contains(app.path), FS.remove(app) == 0, FS.exists(app) {
                    Shell.admin(["rm -rf \(Shell.quote(app.path))"], prompt: "OptiMac doit supprimer l'application qui installe cette extension.")
                }
            }
            return
        }
        guard let p = e.path else { return }
        if FS.remove(p) == 0 && FS.exists(p) {
            Shell.admin(["rm -rf \(Shell.quote(p.path))"])
        }
    }
}

/// Lecture des flux de mise à jour « Sparkle » utilisés par la plupart des applications Mac.
final class SparkleFeed: NSObject, XMLParserDelegate {
    private var best: (String, URL?)?
    private var currentText = ""
    private var itemVersion: String?
    private var itemLink: URL?

    static func latest(_ data: Data) -> (String, URL?)? {
        let p = XMLParser(data: data)
        let d = SparkleFeed()
        p.delegate = d
        p.parse()
        return d.best
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName q: String?, attributes a: [String: String] = [:]) {
        currentText = ""
        if name == "item" { itemVersion = nil; itemLink = nil }
        if name == "enclosure" {
            if let v = a["sparkle:shortVersionString"] ?? a["sparkle:version"] { itemVersion = itemVersion ?? v }
            if let u = a["url"] { itemLink = URL(string: u) }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { currentText += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName q: String?) {
        let t = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if name == "sparkle:shortVersionString", !t.isEmpty { itemVersion = t }
        if name == "item", let v = itemVersion {
            if best == nil || AppsEngine.isNewer(v, than: best!.0) { best = (v, itemLink) }
        }
    }
}
