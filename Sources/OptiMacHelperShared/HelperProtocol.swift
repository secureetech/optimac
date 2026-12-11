import Foundation

/// Assistant système d'OptiMac (démon root, installé une seule fois avec le mot de passe).
/// Il évite de redemander le mot de passe à chaque action protégée, comme l'assistant de CleanMyMac.
public enum HelperInfo {
    public static let label = "com.secureetech.optimac.helper"
    /// À augmenter à chaque changement de l'assistant : OptiMac le met alors à jour tout seul, sans mot de passe.
    public static let version = "1"
    /// Seul OptiMac signé par ELITE ASSISTANCE SL peut donner des ordres à l'assistant.
    public static let clientRequirement =
        "identifier \"com.secureetech.optimac\" and anchor apple generic and certificate leaf[subject.OU] = \"HY2LAK3454\""
    /// Une nouvelle version de l'assistant n'est acceptée que si elle est signée par ELITE ASSISTANCE SL.
    public static let helperRequirement =
        "identifier \"com.secureetech.optimac.helper\" and anchor apple generic and certificate leaf[subject.OU] = \"HY2LAK3454\""
}

@objc public protocol OptiMacHelperProtocol {
    func version(reply: @escaping (String) -> Void)
    /// Exécute des commandes de la liste autorisée (voir CommandPolicy). status 0 = fait.
    func run(_ commands: [String], reply: @escaping (Int32, String) -> Void)
    /// Remplace l'assistant par la version livrée avec OptiMac (signature vérifiée), puis redémarre.
    func update(from path: String, reply: @escaping (Bool, String) -> Void)
}

/// Liste précise de ce que l'assistant accepte de faire : programmes autorisés, pas d'enchaînement
/// caché (|, &, `, $(…)), redirection seulement pour réécrire /etc/hosts.
public enum CommandPolicy {
    public static let programs: Set<String> = [
        "launchctl", "/bin/launchctl", "rm", "mv", "cp", "mkdir", "chown", "chflags",
        "profiles", "/usr/bin/profiles", "grep", "dscacheutil", "killall",
        "networksetup", "/usr/sbin/networksetup", "/usr/sbin/purge",
        "/usr/libexec/ApplicationFirewall/socketfilterfw", "spctl", "defaults"
    ]

    /// Découpe la commande (guillemets simples respectés) en segments séparés par « ; ».
    static func segments(_ cmd: String) -> [[String]]? {
        var segs: [[String]] = [[]], word = "", has = false, quoted = false, escaped = false
        func flush() { if has { segs[segs.count - 1].append(word) }; word = ""; has = false }
        for ch in cmd {
            if quoted { if ch == "'" { quoted = false } else { word.append(ch) }; continue }
            // Seule échappée admise hors guillemets : \' (apostrophe dans un nom de fichier, voir Shell.quote)
            if escaped { guard ch == "'" else { return nil }; word.append(ch); has = true; escaped = false; continue }
            switch ch {
            case "\\": escaped = true
            case "'": quoted = true; has = true
            case " ", "\t": flush()
            case ";": flush(); segs.append([])
            case ">": flush(); segs[segs.count - 1].append(">")
            case "|", "&", "`", "$", "\"", "<", "\n", "(", ")", "*", "?", "~": return nil
            default: word.append(ch); has = true
            }
        }
        if quoted || escaped { return nil }
        flush()
        return segs.filter { !$0.isEmpty }
    }

    public static func allowed(_ cmd: String) -> Bool {
        guard let segs = segments(cmd), !segs.isEmpty else { return false }
        for s in segs {
            guard programs.contains(s[0]) else { return false }
            if let i = s.firstIndex(of: ">") {
                guard s[0] == "grep", i == s.count - 2, s.last == "/etc/hosts" else { return false }
            }
        }
        return true
    }
}
