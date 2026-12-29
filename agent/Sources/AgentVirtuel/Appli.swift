import AppKit
import ServiceManagement
import WebKit

/// La bouée dans la barre du haut, à côté de l'heure, et la fenêtre qui s'ouvre dessous.
final class Appli: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    static var quitter = false
    static let MONTRER = Notification.Name("com.secureetech.agent.montrer")
    var barre: NSStatusItem!, fenetre: NSWindow?, web: WKWebView?
    let file = DispatchQueue(label: "agent.moteur", attributes: .concurrent)

    func applicationDidFinishLaunching(_ n: Notification) {
        // ouvert par le Mac au démarrage : seule la bouée apparaît
        let demarrage = ARGS.contains("--demarrage") || NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: AEKeyword(0x70726474))?.enumCodeValue == OSType(0x6C676974) || (Installation.actif && ProcessInfo.processInfo.systemUptime < 120)
        let autres = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "x").filter { $0.processIdentifier != getpid() }
        if !autres.isEmpty { DistributedNotificationCenter.default().postNotificationName(Self.MONTRER, object: nil, userInfo: nil, deliverImmediately: true); Self.quitter = true; NSApp.terminate(nil); return }
        NSApp.setActivationPolicy(.accessory); menuBase()
        if Installation.proposer() { Self.quitter = true; NSApp.terminate(nil); return }
        poserBouee(); Installation.auDemarrage()
        DistributedNotificationCenter.default().addObserver(forName: Self.MONTRER, object: nil, queue: .main) { [weak self] _ in self?.montrer() }
        // la bouée se pose d'abord : la fenêtre s'ouvre ensuite juste dessous
        if !demarrage { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.montrer() } }
    }
    // ── la bouée ──
    /// À la première ouverture : le plus à droite possible, près de l'heure. Ensuite, elle reste où le client la met.
    func poserBouee() {
        let cle = "NSStatusItem Preferred Position bouee"; if UserDefaults.standard.object(forKey: cle) == nil { UserDefaults.standard.set(0, forKey: cle) }
        barre = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); barre.autosaveName = "bouee"
        if let b = barre.button { let i = NSImage(contentsOfFile: Bundle.main.path(forResource: "bouee", ofType: "png") ?? "") ?? NSImage(); i.size = NSSize(width: 20, height: 20); i.isTemplate = false; b.image = i; b.imageScaling = .scaleProportionallyDown; b.toolTip = "Agent virtuel SecureeTech"; b.setAccessibilityLabel("Agent virtuel SecureeTech"); b.target = self; b.action = #selector(clicBouee); b.sendAction(on: [.leftMouseUp, .rightMouseUp]) }
    }
    @objc func clicBouee() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let m = NSMenu(); for (t, s) in [("Ouvrir l'Agent virtuel", #selector(montrer)), ("Tout vérifier", #selector(verifier))] { m.addItem(withTitle: t, action: s, keyEquivalent: "").target = self }; m.addItem(.separator())
            let d = m.addItem(withTitle: "Ouvrir avec le Mac", action: #selector(bascule), keyEquivalent: ""); d.target = self; d.state = Installation.actif ? .on : .off; m.addItem(withTitle: "Quitter", action: #selector(quitterTout), keyEquivalent: "").target = self
            barre.menu = m; barre.button?.performClick(nil); barre.menu = nil; return }
        if let f = fenetre, f.isVisible, !f.isMiniaturized, f.isKeyWindow || Date().timeIntervalSince(perdu) < 0.6 { f.orderOut(nil); NSApp.setActivationPolicy(.accessory) } else { montrer() }
    }
    var perdu = Date.distantPast
    func windowDidResignKey(_ n: Notification) { perdu = Date() }
    @objc func bascule() { Installation.actif ? Installation.couper() : Installation.allumer() }
    @objc func quitterTout() { Self.quitter = true; NSApp.terminate(nil) }
    @objc func verifier() { montrer(); web?.evaluateJavaScript("proposer('tout',moi('Tout vérifier'))") }

    // ── la fenêtre ──
    static func jour() -> Bool { let h = Calendar.current.component(.hour, from: Date()); return h >= 7 && h < 19 }
    static func fond() -> NSColor { jour() ? NSColor(red: 247 / 255, green: 217 / 255, blue: 196 / 255, alpha: 1) : NSColor(red: 15 / 255, green: 17 / 255, blue: 20 / 255, alpha: 1) }
    @objc func montrer() {
        NSApp.setActivationPolicy(.regular)
        if fenetre == nil {
            let e = (barre?.button?.window?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800), l: CGFloat = 520, h = min(820, e.height - 24)
            // sous la bouée, sans sortir de l'écran
            let b = barre?.button?.window?.frame, x = min(max(e.minX + 12, (b?.midX ?? e.maxX) - l / 2), e.maxX - l - 12)
            let f = NSWindow(contentRect: NSRect(x: x, y: e.maxY - h - 8, width: l, height: h), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            f.title = "Agent virtuel SecureeTech"; f.minSize = NSSize(width: 380, height: 480); f.isReleasedWhenClosed = false; f.delegate = self; f.backgroundColor = Self.fond(); f.titlebarAppearsTransparent = true; f.appearance = NSAppearance(named: Self.jour() ? .aqua : .darkAqua); f.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            let c = WKWebViewConfiguration(); c.userContentController.add(self, name: "agent"); c.websiteDataStore = .default()
            let w = WKWebView(frame: .zero, configuration: c); w.setValue(false, forKey: "drawsBackground"); w.navigationDelegate = self; w.autoresizingMask = [.width, .height]; w.frame = f.contentView!.bounds; f.contentView!.addSubview(w); web = w; fenetre = f
            if let u = Bundle.main.url(forResource: "index", withExtension: "html") { w.loadFileURL(u, allowingReadAccessTo: u) }
        }
        fenetre?.backgroundColor = Self.fond(); fenetre?.appearance = NSAppearance(named: Self.jour() ? .aqua : .darkAqua)
        fenetre?.deminiaturize(nil); fenetre?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); if let w = web { fenetre?.makeFirstResponder(w) }
    }
    func windowWillClose(_ n: Notification) { NSApp.setActivationPolicy(.accessory) }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { montrer(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    /// Commande et Q ferme la fenêtre ; la bouée reste. « Quitter », dans le menu de la bouée, arrête tout. Un redémarrage du Mac aussi.
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        let r = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(0x7768793F)) // « why? » : extinction ou fermeture de session
        if Self.quitter || r != nil { return .terminateNow }; fenetre?.close(); return .terminateCancel
    }
    func menuBase() { // sans ce menu, copier et coller ne marchent pas dans la case
        let m = NSMenu(); let a1 = NSMenuItem(); m.addItem(a1); let x = NSMenu(); x.addItem(withTitle: "Fermer la fenêtre", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"); x.addItem(withTitle: "Quitter l'Agent virtuel", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); a1.submenu = x
        let e = NSMenuItem(); m.addItem(e); let y = NSMenu(title: "Édition"); for (t, s, k) in [("Annuler", "undo:", "z"), ("Couper", "cut:", "x"), ("Copier", "copy:", "c"), ("Coller", "paste:", "v"), ("Tout sélectionner", "selectAll:", "a")] { y.addItem(withTitle: t, action: Selector((s)), keyEquivalent: k) }; e.submenu = y; NSApp.mainMenu = m
    }
    // La fenêtre n'affiche que sa propre page : aucun contenu venu d'Internet.
    func webView(_ w: WKWebView, decidePolicyFor a1: WKNavigationAction, decisionHandler d: @escaping (WKNavigationActionPolicy) -> Void) { d(a1.request.url?.isFileURL == true && a1.request.url?.lastPathComponent == "index.html" ? .allow : .cancel) }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { noter("affichage relancé"); w.reload() }

    // ── les demandes de la page ──
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.frameInfo.isMainFrame, let d = m.body as? D, let n = d["n"] as? Int, let q = d["quoi"] as? String else { return }; let i = d["id"] as? String ?? "", p = d["p"] as? D ?? [:]
        func rendre(_ r: D) { let t = json(r); DispatchQueue.main.async { self.web?.evaluateJavaScript("recu(\(n),\(t.replacingOccurrences(of: "\u{2028}", with: " ").replacingOccurrences(of: "\u{2029}", with: " ")))") } }
        if q == "choisir" { let o = NSOpenPanel(); o.canChooseDirectories = i == "dossier"; o.canChooseFiles = i != "dossier"; o.message = i == "dossier" ? "Choisissez le dossier" : "Choisissez le fichier"; o.prompt = "Choisir"; o.directoryURL = URL(fileURLWithPath: MAISON + (i == "dossier" ? "" : "/Downloads")); o.beginSheetModal(for: fenetre!) { r in rendre(r == .OK && o.url != nil ? ["ok": true, "f": o.url!.path, "nom": o.url!.lastPathComponent] : ["ok": false]) }; return }
        if q == "pret" { rendre(["ok": true]); return }
        file.async { rendre(Moteur.appeler(q, i, p)) }
    }
}

/// Installation dans Applications, et ouverture avec le Mac.
enum Installation {
    static let ETIQ = "com.secureetech.agent", PLIST = MAISON + "/Library/LaunchAgents/com.secureetech.agent.plist", R = UserDefaults.standard
    static var place: Bool { let p = Bundle.main.bundleURL.resolvingSymlinksInPath().path; return p.hasPrefix("/Applications/") || p.hasPrefix(MAISON + "/Applications/") }
    /// Ouvert depuis l'image disque ou les téléchargements : on propose de l'installer. Rend vrai s'il repart d'Applications.
    static func proposer() -> Bool {
        guard !place, Bundle.main.bundleURL.pathExtension == "app", !ARGS.contains("--ici") else { return false }; NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
        let q = NSAlert(); q.messageText = "Installer l'Agent virtuel sur ce Mac ?"; q.informativeText = "Il se range dans Applications. La bouée apparaît en haut de l'écran, près de l'heure, à chaque démarrage du Mac."; q.addButton(withTitle: "Installer"); q.addButton(withTitle: "Plus tard"); guard q.runModal() == .alertFirstButtonReturn else { NSApp.setActivationPolicy(.accessory); return false }
        for d in ["/Applications/Agent virtuel.app", MAISON + "/Applications/Agent virtuel.app"] {
            try? FM.createDirectory(atPath: (d as NSString).deletingLastPathComponent, withIntermediateDirectories: true); let neuf = d + ".neuf"; try? FM.removeItem(atPath: neuf); guard lancer("/usr/bin/ditto", [Bundle.main.bundlePath, neuf], 120).ok else { continue }; try? FM.removeItem(atPath: d); if (try? FM.moveItem(atPath: neuf, toPath: d)) == nil { try? FM.removeItem(atPath: neuf); continue }
            lancer("/usr/bin/xattr", ["-dr", "com.apple.quarantine", d], 20); lancer("/usr/bin/open", ["-n", d], 15); return true }
        let e = NSAlert(); e.messageText = "Je n'ai pas réussi à l'installer"; e.informativeText = "Faites glisser l'icône sur le dossier Applications, puis ouvrez l'Agent virtuel depuis Applications."; e.runModal(); return false
    }
    static var actif: Bool { if #available(macOS 13, *) { return SMAppService.mainApp.status == .enabled }; return la(PLIST) }
    /// À la première ouverture seulement. Si le client le coupe ensuite, on respecte son choix.
    static func auDemarrage() { guard place, !R.bool(forKey: "demarrageRegle") else { return }; R.set(true, forKey: "demarrageRegle"); allumer() }
    static func allumer() {
        if #available(macOS 13, *) { do { try SMAppService.mainApp.register() } catch { noter("démarrage : \(error.localizedDescription)") }; return }
        let d: D = ["Label": ETIQ, "ProgramArguments": [Bundle.main.executablePath ?? "", "--demarrage"], "RunAtLoad": true, "ProcessType": "Interactive"]; try? FM.createDirectory(atPath: MAISON + "/Library/LaunchAgents", withIntermediateDirectories: true); if let x = try? PropertyListSerialization.data(fromPropertyList: d, format: .xml, options: 0) { try? x.write(to: URL(fileURLWithPath: PLIST)) }
    }
    static func couper() { if #available(macOS 13, *) { try? SMAppService.mainApp.unregister() }; try? FM.removeItem(atPath: PLIST) }
}
