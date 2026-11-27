import AppKit

/// Installation dans le dossier Applications. Lancé depuis l'image disque (.dmg) ou depuis Téléchargements,
/// OptiMac ne peut ni apparaître dans les Applications ni se relancer au démarrage du Mac :
/// il propose donc de s'installer lui-même, puis redémarre depuis Applications.
enum SelfInstall {
    /// Dossier Applications du Mac, sinon celui de l'utilisateur : OptiMac ne demande jamais le mot de passe pour s'installer.
    static var targets: [URL] {
        [URL(fileURLWithPath: "/Applications/OptiMac.app"), FS.home.appendingPathComponent("Applications/OptiMac.app")]
    }

    /// Copie OptiMac à l'emplacement donné. Renvoie vrai si la copie est complète.
    private static func copy(_ source: URL, to target: URL) -> Bool {
        let fm = FileManager.default
        FS.ensureDir(target.deletingLastPathComponent())
        try? fm.removeItem(at: target)
        if (try? fm.copyItem(at: source, to: target)) == nil {
            try? fm.removeItem(at: target)
            Shell.run("/usr/bin/ditto", [source.path, target.path], timeout: 120)
        }
        return fm.fileExists(atPath: target.appendingPathComponent("Contents/MacOS/OptiMac").path)
    }

    static var isInstalled: Bool {
        let path = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        return path.hasPrefix("/Applications/") || path.hasPrefix(FS.home.appendingPathComponent("Applications").path + "/")
    }

    /// Renvoie vrai si OptiMac s'est installé et va se relancer (il faut alors arrêter le démarrage en cours).
    static func offerIfNeeded() -> Bool {
        guard !isInstalled, Bundle.main.bundleURL.pathExtension == "app" else { return false }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Installer OptiMac sur ce Mac ?"
        a.informativeText = "OptiMac va se copier dans le dossier Applications. Il apparaîtra alors dans vos applications et se lancera à chaque démarrage du Mac pour veiller sur lui."
        a.addButton(withTitle: "Installer")
        a.addButton(withTitle: "Plus tard")
        guard a.runModal() == .alertFirstButtonReturn else { return false }

        let source = Bundle.main.bundleURL
        guard let target = targets.first(where: { copy(source, to: $0) }) else {
            let e = NSAlert()
            e.messageText = "Installation impossible"
            e.informativeText = "Glissez l'icône OptiMac sur le dossier Applications, puis ouvrez OptiMac depuis Applications."
            e.runModal()
            return false
        }
        // Sans cette étiquette de téléchargement, macOS ouvre la copie sans nouvel avertissement.
        Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", target.path])
        Shell.run("/usr/bin/open", ["-n", target.path, "--args", "--fresh"])
        return true
    }
}
