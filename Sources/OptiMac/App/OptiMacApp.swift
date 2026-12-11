import SwiftUI
import AppKit
import UserNotifications

/// Point d'entrée d'OptiMac.
@main
@MainActor
enum OptiMacMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    let settings = AppSettings()
    let license = LicenseManager()
    let monitor = Monitor()
    let updater = Updater()
    let remoteWatch = RemoteWatch()
    lazy var model = Model(license: license, settings: settings)

    var window: NSWindow?
    private var statusItem: NSStatusItem?
    private var premiumItem: NSMenuItem?
    private var callbackItem: NSMenuItem?
    private var hourly: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Mode « visite » : captures d'écran automatiques (utilisé par la compilation GitHub)
        if let i = CommandLine.arguments.firstIndex(of: "--tour"), i + 1 < CommandLine.arguments.count {
            Sound.muted = true
            runTour(into: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            return
        }
        // Contrôle automatique de la détection (utilisé par la compilation GitHub) : analyse un dossier et affiche le résultat.
        if let i = CommandLine.arguments.firstIndex(of: "--analyse"), i + 1 < CommandLine.arguments.count {
            for t in ThreatEngine.scanFolder(URL(fileURLWithPath: CommandLine.arguments[i + 1])) {
                print("MENACE\t\(t.type)\t\(t.location)\t\(t.detail)")
            }
            exit(0)
        }
        NSApp.setActivationPolicy(.regular)
        settings.applyAppearance()
        if SelfInstall.offerIfNeeded() {
            allowQuit = true
            NSApp.terminate(nil)
            return
        }

        // OptiMac permanent : c'est l'agent lancé par macOS (« --login ») qui reste actif en continu.
        // Ouvert à la main, OptiMac passe le relais à cet agent et lui demande d'afficher la fenêtre.
        let atLogin = CommandLine.arguments.contains("--login")
        if !atLogin && handOffToAgent() {
            allowQuit = true
            NSApp.terminate(nil)
            return
        }
        if atLogin && settings.launchAtLogin { StartupEngine.setLaunchAtLogin(true) }

        installErrorReporting()
        buildMenu()
        buildStatusItem()
        UNUserNotificationCenter.current().delegate = self
        Notifier.requestPermission()
        remoteWatch.start(settings: settings)

        DistributedNotificationCenter.default().addObserver(forName: AppDelegate.showRequest, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.showWindow() }
        }
        // Extinction, redémarrage ou fermeture de session : là, OptiMac doit vraiment se fermer.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.allowQuit = true }
        }

        // Démarrage silencieux : au démarrage du Mac, seule l'icône près de l'horloge apparaît.
        if atLogin { NSApp.setActivationPolicy(.accessory) } else { showWindow() }
        // Assistant système : installé une seule fois (mot de passe) à la première ouverture, mis à jour ensuite sans mot de passe.
        if atLogin { SystemHelper.updateIfInstalled() } else { SystemHelper.offerAtFirstLaunch() }

        Task {
            await license.bootstrap()
            await checkForUpdate()
            if atLogin {
                if settings.notifStartup && !license.isPremium {
                    Notifier.post("OptiMac veille sur votre Mac", "Lancez une analyse pour voir ce qui peut être nettoyé.")
                }
                if license.isPremium && settings.autoClean == .startup { model.autoCleanNow() }
                model.checkStartupAfterBoot()
            }
            model.backgroundTick()
        }

        hourly = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            guard let strong = self else { return }
            Task { @MainActor in
                strong.model.backgroundTick()
                await strong.license.heartbeat()
                await strong.checkForUpdate()
            }
        }
    }

    // MARK: Toujours actif

    static let showRequest = Notification.Name("com.secureetech.optimac.show")
    /// Vrai seulement quand OptiMac doit réellement se fermer (arrêt du Mac, arrêt complet demandé, installation).
    var allowQuit = false

    private func otherInstances() -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? StartupEngine.selfLabel)
            .filter { $0.processIdentifier != getpid() }
    }

    /// Passe le relais à l'agent permanent. Renvoie faux si OptiMac doit continuer lui-même
    /// (option désactivée, pas installé dans Applications, ou macOS refuse l'agent).
    private func handOffToAgent() -> Bool {
        guard settings.launchAtLogin, SelfInstall.isInstalled else { return false }
        let changed = StartupEngine.setLaunchAtLogin(true)
        if changed || CommandLine.arguments.contains("--fresh") {
            // Nouvelle version ou nouvel emplacement : l'ancienne copie laisse sa place.
            for other in otherInstances() { other.forceTerminate() }
            StartupEngine.startAgent(reload: true)
        } else if otherInstances().isEmpty {
            StartupEngine.startAgent(reload: false)
        }
        for _ in 0..<24 {
            if !otherInstances().isEmpty {
                Thread.sleep(forTimeInterval: 1.2)
                DistributedNotificationCenter.default().postNotificationName(AppDelegate.showRequest, object: nil, userInfo: nil, deliverImmediately: true)
                return true
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return false
    }

    /// Cmd+Q et « Quitter » ferment seulement la fenêtre : la protection continue près de l'horloge.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if allowQuit { return .terminateNow }
        window?.close()
        NSApp.setActivationPolicy(.accessory)
        return .terminateCancel
    }

    /// Arrêt complet demandé dans les Paramètres.
    func quitCompletely() {
        allowQuit = true
        StartupEngine.stopAgent()
        NSApp.terminate(nil)
    }

    /// Recherche une nouvelle version ; la fenêtre de mise à jour s'affiche au plus une fois par jour.
    func checkForUpdate() async {
        await updater.check()
        guard let v = updater.latest else { return }
        let last = settings.date("lastUpdatePrompt") ?? .distantPast
        guard Date().timeIntervalSince(last) > 86400 else { return }
        settings.setDate("lastUpdatePrompt", Date())
        Notifier.post("Mise à jour d'OptiMac disponible", "La version \(v) est prête à être installée.")
        Sound.found.play()
        model.showUpdate = true
        showWindow()
    }

    // MARK: Fenêtre

    func showWindow() {
        NSApp.setActivationPolicy(.regular)
        if window == nil {
            let root = Themed { RootView() }
                .environmentObject(model)
                .environmentObject(license)
                .environmentObject(settings)
                .environmentObject(monitor)
                .environmentObject(updater)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.title = "OptiMac"
            w.minSize = NSSize(width: 1080, height: 720)
            w.contentView = NSHostingView(rootView: root)
            w.center()
            w.setFrameAutosaveName("OptiMacMain")
            w.isReleasedWhenClosed = false
            w.delegate = self
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        // OptiMac reste actif dans la barre des menus (comme OptiPC dans la zone de notification).
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // Notification cliquée → ouvrir la fenêtre
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in self.showWindow() }
        completionHandler()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    // MARK: Icône dans la barre des menus (près de l'horloge)

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let img = Logo.image?.copy() as? NSImage {
            img.size = NSSize(width: 18, height: 18)
            item.button?.image = img
        } else {
            item.button?.title = "S"
        }
        item.button?.toolTip = "OptiMac"
        let menu = NSMenu()
        menu.addItem(withTitle: "Ouvrir OptiMac", action: #selector(menuOpen), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Analyser mon Mac", action: #selector(menuScan), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Nettoyer maintenant", action: #selector(menuClean), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Libérer la mémoire", action: #selector(menuMemory), keyEquivalent: "").target = self
        menu.addItem(.separator())
        let callback = menu.addItem(withTitle: "Être rappelé par un technicien", action: #selector(menuCallback), keyEquivalent: "")
        callback.target = self
        callbackItem = callback
        let premium = menu.addItem(withTitle: "Passer à Premium", action: #selector(menuPremium), keyEquivalent: "")
        premium.target = self
        premiumItem = premium
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter OptiMac", action: #selector(menuQuit), keyEquivalent: "").target = self
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    /// À chaque ouverture du menu : « Passer à Premium » et « Être rappelé par un technicien »
    /// disparaissent quand la licence Premium est active.
    func menuNeedsUpdate(_ menu: NSMenu) {
        premiumItem?.isHidden = license.isPremium
        callbackItem?.isHidden = license.isPremium
    }

    @objc private func menuQuit() { quitCompletely() }
    @objc private func menuOpen() { showWindow() }
    @objc private func menuScan() { showWindow(); model.section = .home; model.startScan() }
    @objc private func menuClean() { showWindow(); model.section = .clean; model.loadCleanup() }
    @objc private func menuMemory() { model.freeMemory() }
    @objc private func menuCallback() { showWindow(); model.showCallback = true }
    @objc private func menuPremium() { showWindow(); model.premiumFeature = nil; model.showPremium = true }
    @objc private func menuAbout() { showWindow(); model.section = .settings }
    @objc private func menuSettings() { showWindow(); model.section = .settings }

    // MARK: Menu de l'application

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "À propos d'OptiMac", action: #selector(menuAbout), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Paramètres…", action: #selector(menuSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Masquer OptiMac", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Fermer OptiMac (reste actif près de l'horloge)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Édition")
        edit.addItem(withTitle: "Couper", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copier", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Coller", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Tout sélectionner", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let winItem = NSMenuItem()
        main.addItem(winItem)
        let win = NSMenu(title: "Fenêtre")
        win.addItem(withTitle: "Réduire", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Fermer", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = win
        NSApp.mainMenu = main
    }

    // MARK: Remontée des erreurs vers le serveur SecureeTech

    private func installErrorReporting() {
        NSSetUncaughtExceptionHandler { e in
            ErrorLog.write("Exception : \(e.name.rawValue) — \(e.reason ?? "")")
            ErrorReport.send("Exception : \(e.name.rawValue) — \(e.reason ?? "")", wait: true)
        }
    }
}

/// Envoi non bloquant des erreurs à api.secureetech.com (sans donnée personnelle).
enum ErrorReport {
    static func send(_ message: String, wait: Bool = false) {
        var req = URLRequest(url: URL(string: "https://api.secureetech.com/v1/error-report")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["product": "optimac", "version": SystemInfo.appVersion, "os": SystemInfo.osVersion,
                                   "machine_id": SystemInfo.machineID, "message": String(message.prefix(2000))]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: req) { _, _, _ in sem.signal() }.resume()
        if wait { _ = sem.wait(timeout: .now() + 3) }
    }
}
