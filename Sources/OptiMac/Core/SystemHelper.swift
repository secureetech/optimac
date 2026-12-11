import Foundation
import Security
import OptiMacHelperShared

/// Assistant système d'OptiMac (comme celui de CleanMyMac) : installé une seule fois avec le mot de passe,
/// il fait ensuite toutes les actions protégées (démarrage, désinstallations, menaces…) sans redemander.
/// S'il est absent ou si OptiMac n'est pas signé, OptiMac revient à la fenêtre de mot de passe de macOS.
enum SystemHelper {
    static let label = HelperInfo.label
    static let installedPath = "/Library/PrivilegedHelperTools/\(HelperInfo.label)"
    static let plistPath = "/Library/LaunchDaemons/\(HelperInfo.label).plist"
    static var bundledHelper: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LaunchServices/\(HelperInfo.label)") }
    static var bundledPlist: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/\(HelperInfo.label).plist") }

    /// L'assistant n'accepte qu'OptiMac signé ELITE ASSISTANCE SL : inutile de l'installer depuis une version de développement.
    static let usable: Bool = {
        guard FileManager.default.fileExists(atPath: bundledHelper.path) else { return false }
        var me: SecCode?, req: SecRequirement?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me = me,
              SecRequirementCreateWithString(HelperInfo.clientRequirement as CFString, [], &req) == errSecSuccess else { return false }
        return SecCodeCheckValidity(me, [], req) == errSecSuccess
    }()

    static var installed: Bool {
        FileManager.default.fileExists(atPath: installedPath) && FileManager.default.fileExists(atPath: plistPath)
    }

    private final class Box<T> { var value: T?; let sem = DispatchSemaphore(value: 0) }

    /// Appel synchrone de l'assistant (à faire hors du fil principal). nil = assistant injoignable.
    private static func call<T>(timeout: TimeInterval, _ body: (OptiMacHelperProtocol, @escaping (T) -> Void) -> Void) -> T? {
        let c = NSXPCConnection(machServiceName: label, options: .privileged)
        c.remoteObjectInterface = NSXPCInterface(with: OptiMacHelperProtocol.self)
        c.resume()
        defer { c.invalidate() }
        let box = Box<T>()
        guard let proxy = c.remoteObjectProxyWithErrorHandler({ _ in box.sem.signal() }) as? OptiMacHelperProtocol else { return nil }
        body(proxy) { v in box.value = v; box.sem.signal() }
        _ = box.sem.wait(timeout: .now() + timeout)
        return box.value
    }

    static func version() -> String? { call(timeout: 10) { p, done in p.version(reply: done) } }

    private static let installPrompt = "OptiMac installe son assistant système. Vous n'aurez plus à saisir votre mot de passe dans OptiMac."

    private static var installCommands: [String] {
        let q = Shell.quote
        return ["mkdir -p /Library/PrivilegedHelperTools",
                "/bin/launchctl bootout system/\(label)",
                "cp \(q(bundledHelper.path)) \(q(installedPath))",
                "chown root:wheel \(q(installedPath))", "chmod 544 \(q(installedPath))",
                "cp \(q(bundledPlist.path)) \(q(plistPath))",
                "chown root:wheel \(q(plistPath))", "chmod 644 \(q(plistPath))",
                "/bin/launchctl bootstrap system \(q(plistPath))"]
    }

    /// Installe l'assistant : la seule fois où OptiMac demande le mot de passe.
    @discardableResult
    static func install() -> Bool {
        Shell.passwordWindow(installCommands, prompt: installPrompt).ok && version() != nil
    }

    /// Assistant prêt à l'emploi ? Le met à jour sans mot de passe si OptiMac est plus récent,
    /// et l'installe (mot de passe une seule fois) seulement si `installIfMissing`.
    static func ready(installIfMissing: Bool) -> Bool {
        guard usable else { return false }
        if installed, let v = version() {
            if v == HelperInfo.version { return true }
            let updated: Bool? = call(timeout: 30) { p, done in p.update(from: bundledHelper.path) { ok, _ in done(ok) } }
            if updated == true, version() == HelperInfo.version { return true }
        }
        return installIfMissing ? install() : false
    }

    /// Exécute des commandes administrateur par l'assistant. nil = assistant indisponible (OptiMac demandera le mot de passe).
    static func run(_ commands: [String]) -> Shell.Result? {
        // Commande hors de la liste autorisée de l'assistant : fenêtre de mot de passe de macOS, comme avant.
        guard usable, commands.allSatisfy(CommandPolicy.allowed) else { return nil }
        if ready(installIfMissing: false),
           let r: (Int32, String) = call(timeout: 900, { p, done in p.run(commands) { s, log in done((s, log)) } }) {
            return Shell.Result(status: r.0, out: "", err: r.1)
        }
        // Assistant absent : une seule fenêtre de mot de passe installe l'assistant ET fait l'action demandée.
        return Shell.passwordWindow(installCommands + commands, prompt: installPrompt)
    }

    /// À la première ouverture d'OptiMac (fenêtre affichée) : installe l'assistant une fois pour toutes.
    static func offerAtFirstLaunch() {
        let key = "assistantPropose"
        guard usable, !UserDefaults.standard.bool(forKey: key) else { updateIfInstalled(); return }
        UserDefaults.standard.set(true, forKey: key)
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 2) { _ = ready(installIfMissing: true) }
    }

    /// Nouvelle version d'OptiMac : met l'assistant à jour sans mot de passe.
    static func updateIfInstalled() {
        guard usable, installed else { return }
        DispatchQueue.global(qos: .utility).async { _ = ready(installIfMissing: false) }
    }
}
