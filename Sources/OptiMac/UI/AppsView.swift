import SwiftUI
import AppKit

enum AppsTab: String, CaseIterable, Identifiable {
    case uninstall, menubar, updates, startup, extensions
    var id: String { rawValue }
    var title: String {
        switch self {
        case .uninstall: return "Désinstaller"
        case .menubar: return "Près de l'horloge"
        case .updates: return "Mises à jour"
        case .startup: return "Démarrage"
        case .extensions: return "Extensions"
        }
    }
    var icon: String {
        switch self {
        case .uninstall: return "trash"
        case .menubar: return "menubar.rectangle"
        case .updates: return "arrow.down.circle"
        case .startup: return "power"
        case .extensions: return "puzzlepiece"
        }
    }
}

struct AppsView: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var license: LicenseManager
    @Environment(\.palette) private var p
    @State private var tab: AppsTab = .uninstall
    @State private var search = ""
    @State private var onlyUnused = false
    @State private var sort: AppSort = .size
    @State private var picked = Set<String>()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(alignment: .bottom) {
                    SectionTitle(title: "Applications", subtitle: "Désinstallation complète, suppression forcée des logiciels récalcitrants, mises à jour, démarrage et extensions.")
                    Button(action: { model.loadApps() }) { Label("Actualiser", systemImage: "arrow.clockwise") }
                        .buttonStyle(GlassButtonStyle())
                }
                .appear(0)

                HStack(spacing: 8) {
                    ForEach(AppsTab.allCases) { t in
                        Button(action: { withAnimation(.spring()) { tab = t } }) {
                            HStack(spacing: 6) { Image(systemName: t.icon); Text(t.title) }
                                .font(.system(size: 12.5, weight: tab == t ? .bold : .medium, design: .rounded))
                                .foregroundColor(tab == t ? .white : p.text)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(ZStack {
                                    if tab == t { Capsule().fill(AnyShapeStyleFill.accent) } else { GlassBackground(radius: 16) }
                                })
                        }
                        .buttonStyle(PlainHover())
                    }
                    Spacer()
                }
                .appear(1)

                if model.appsLoading {
                    LoadingCard(text: "Inventaire des applications…")
                } else {
                    switch tab {
                    case .uninstall: uninstallTab
                    case .menubar: menubarTab
                    case .updates: updatesTab
                    case .startup: startupTab
                    case .extensions: extensionsTab
                    }
                }
            }
            .padding(26)
        }
        .onAppear { if model.apps.isEmpty && !model.appsLoading { model.loadApps() } }
    }

    // MARK: Désinstaller

    private var filtered: [AppItem] {
        let sixMonths = Date().addingTimeInterval(-180 * 86400)
        let list = model.apps.filter { a in
            (search.isEmpty || a.name.localizedCaseInsensitiveContains(search))
                && (!onlyUnused || (a.lastUsed ?? .distantPast) < sixMonths)
        }
        switch sort {
        case .size: return list.sorted { $0.size > $1.size }
        case .name: return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .unused: return list.sorted { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        }
    }

    private var pickedApps: [AppItem] { model.apps.filter { picked.contains($0.id) } }

    private func removePicked(force: Bool) {
        let list = pickedApps
        let names = list.prefix(6).map(\.name).joined(separator: ", ") + (list.count > 6 ? "…" : "")
        let title = force ? "Suppression forcée de \(list.count) application(s) ?" : "Désinstaller \(list.count) application(s) ?"
        if Confirm.ask(title, "\(names)\n\nLes applications et tous leurs fichiers seront supprimés. Un seul mot de passe sera demandé.",
                       ok: force ? "Forcer la suppression" : "Désinstaller", danger: true) {
            model.uninstall(list, force: force)
            picked = []
        }
    }

    private var uninstallTab: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundColor(p.muted)
                    TextField("Rechercher une application", text: $search)
                        .textFieldStyle(PlainTextFieldStyle())
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(GlassBackground(radius: 12))
                Picker("", selection: $sort) {
                    ForEach(AppSort.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .frame(width: 190)
                Toggle("Inutilisées depuis 6 mois", isOn: $onlyUnused)
                    .toggleStyle(SwitchToggleStyle(tint: Palette.accent))
                    .font(.system(size: 12.5))
            }
            HStack(spacing: 8) {
                Button(picked.count == filtered.count && !filtered.isEmpty ? "Tout décocher" : "Tout cocher") {
                    picked = picked.count == filtered.count ? [] : Set(filtered.map(\.id))
                }
                .buttonStyle(GlassButtonStyle())
                Muted(picked.isEmpty ? "Cochez plusieurs applications pour les désinstaller d'un coup. Les plus grosses sont en haut."
                                     : "\(picked.count) application(s) cochée(s) · \(Fmt.bytes(pickedApps.reduce(0) { $0 + $1.size }))")
                Spacer()
                if !picked.isEmpty {
                    Button(action: { removePicked(force: true) }) {
                        HStack(spacing: 4) { Image(systemName: "bolt.fill"); Text("Forcer") }
                    }
                    .buttonStyle(GlassButtonStyle(danger: true))
                    Button(action: { removePicked(force: false) }) {
                        Label("Désinstaller la sélection", systemImage: "trash")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: picked.isEmpty)
            ForEach(Array(filtered.enumerated()), id: \.element.id) { i, a in
                AppRow(app: a, on: picked.contains(a.id), biggest: filtered.first?.size ?? 0,
                       toggle: {
                           if picked.contains(a.id) { picked.remove(a.id) } else { picked.insert(a.id) }
                           Sound.click.play()
                       },
                       uninstall: {
                           if Confirm.ask("Désinstaller \(a.name) ?", "L'application et ses fichiers seront supprimés.", ok: "Désinstaller", danger: true) {
                               model.uninstall([a], force: false)
                           }
                       },
                       force: {
                           if Confirm.ask("Suppression forcée de \(a.name) ?", "OptiMac va fermer l'application de force, retirer ce qui la relance et supprimer tous ses fichiers, même protégés.", ok: "Forcer la suppression", danger: true) {
                               model.uninstall([a], force: true)
                           }
                       })
                    .appear(min(i, 14))
            }
        }
    }

    // MARK: Barre des menus

    private var menubarTab: some View {
        VStack(spacing: 10) {
            GlassCard(tint: Palette.warning) {
                HStack(spacing: 12) {
                    IconBubble(symbol: "menubar.rectangle", color: Palette.warning)
                    VStack(alignment: .leading, spacing: 3) {
                        Strong("Logiciels affichés en haut de l'écran, près de l'horloge")
                        Muted("Certains refusent de se fermer ou de se désinstaller (faux antivirus, outils de prise en main à distance…). OptiMac peut les fermer et les supprimer de force.")
                    }
                }
            }
            if model.menuBarApps.isEmpty { GlassCard { Muted("Aucun logiciel tiers dans la barre des menus.") } }
            ForEach(model.menuBarApps) { m in
                GlassCard(padding: 12) {
                    HStack(spacing: 12) {
                        if let icon = m.icon { Image(nsImage: icon).resizable().frame(width: 32, height: 32) }
                        VStack(alignment: .leading, spacing: 2) {
                            Strong(m.name, size: 13.5)
                            Muted(m.url?.path ?? m.bundleID, size: 11).lineLimit(1)
                        }
                        Spacer()
                        Button("Quitter de force") {
                            PerformanceEngine.quit(m.pid, force: true)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { model.menuBarApps = AppsEngine.menuBarApps() }
                        }
                        .buttonStyle(GlassButtonStyle())
                        if !license.isPremium { PremiumTag() }
                        Button("Supprimer de force") {
                            if Confirm.ask("Supprimer \(m.name) de force ?", "Le logiciel sera fermé et supprimé avec tous ses fichiers, même protégés.", ok: "Supprimer", danger: true) {
                                model.forceRemoveMenuBar(m)
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: Mises à jour

    private var updatesTab: some View {
        let withUpdates = model.apps.filter { $0.update != nil }
        return VStack(spacing: 10) {
            GlassCard {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Strong(model.updatesLoading ? "Recherche des mises à jour…" : (withUpdates.isEmpty ? "Vos applications sont à jour" : "\(withUpdates.count) mise(s) à jour disponible(s)"))
                        Muted("App Store et applications avec mise à jour intégrée.")
                    }
                    Spacer()
                    if model.updatesLoading { Spinner() } else {
                        Button("Rechercher") { model.checkUpdates() }.buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
            HStack {
                Button("Mettre à jour macOS") {
                    Links.open(URL(string: "x-apple.systempreferences:com.apple.preferences.softwareupdate")!)
                }
                .buttonStyle(GlassButtonStyle())
                Spacer()
            }
            ForEach(withUpdates) { a in
                GlassCard(padding: 12) {
                    HStack(spacing: 12) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: a.url.path)).resizable().frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Strong(a.name, size: 13.5)
                            Muted("\(a.version) → \(a.update ?? "")", size: 11.5)
                        }
                        Spacer()
                        Button("Mettre à jour") {
                            if let l = a.updateLink { Links.open(l) } else { NSWorkspace.shared.open(a.url) }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: Démarrage

    private var startupTab: some View {
        let updaters = model.startup.filter { $0.updater && $0.enabled }
        return VStack(spacing: 8) {
            GlassCard(padding: 14, tint: Palette.blue) {
                Muted("Désactiver un élément ne supprime pas le logiciel : il ne se lance simplement plus tout seul. Vous pouvez le réactiver à tout moment. Les logiciels SecureeTech ne sont pas listés : ils restent toujours actifs.")
            }
            if !updaters.isEmpty {
                GlassCard(padding: 14, tint: Palette.accent) {
                    HStack(spacing: 12) {
                        IconBubble(symbol: "arrow.triangle.2.circlepath", color: Palette.accent, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Strong("Mises à jour envahissantes (\(updaters.count))", size: 13.5)
                            Muted("Microsoft AutoUpdate, Google, Adobe… : ces programmes ouvrent des fenêtres et tournent en permanence. OptiMac peut les couper en un clic (réversible).", size: 11.5)
                        }
                        Spacer()
                        Button("Tout couper") { model.setStartup(updaters, enabled: false) }.buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
            if model.startupDenied {
                GlassCard(padding: 14, tint: Palette.warning) {
                    HStack(spacing: 12) {
                        IconBubble(symbol: "lock.shield", color: Palette.warning, size: 32)
                        Muted("macOS n'a pas autorisé OptiMac à lire les applications qui s'ouvrent à la connexion. Autorisez « OptiMac » dans Réglages › Confidentialité et sécurité › Automatisation, puis cliquez sur Actualiser.")
                        Spacer()
                        Button("Ouvrir les réglages") {
                            Links.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                        }
                        .buttonStyle(GlassButtonStyle())
                    }
                }
            }
            if model.startup.contains(where: \.enabled) {
                HStack(spacing: 8) {
                    let active = model.startup.filter(\.enabled)
                    let all = model.selectedStartup.count == active.count
                    Button(all ? "Tout désélectionner" : "Tout sélectionner") {
                        model.selectedStartup = all ? [] : Set(active.map(\.id))
                    }
                    .buttonStyle(GlassButtonStyle())
                    Muted("\(model.selectedStartup.count) sélectionné(s) · un seul mot de passe pour toute la sélection", size: 12)
                    Spacer()
                    Button("Désactiver la sélection") {
                        model.setStartup(active.filter { model.selectedStartup.contains($0.id) }, enabled: false)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.selectedStartup.isEmpty)
                }
            }
            ForEach(model.startup) { s in
                GlassCard(padding: 12) {
                    HStack(spacing: 12) {
                        Button(action: {
                            if model.selectedStartup.contains(s.id) { model.selectedStartup.remove(s.id) } else { model.selectedStartup.insert(s.id) }
                        }) { CheckCircle(on: model.selectedStartup.contains(s.id)) }
                            .buttonStyle(PlainHover())
                            .disabled(!s.enabled)
                            .opacity(s.enabled ? 1 : 0.25)
                        IconBubble(symbol: s.kind == .loginItem ? "person.crop.circle" : (s.kind == .daemon ? "gearshape.2" : "bolt.horizontal"),
                                   color: !s.enabled ? p.muted : (s.useless ? Palette.warning : Palette.blue), size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Strong(s.name, size: 13.5)
                                if !s.enabled { Tag(text: "Désactivé", color: p.muted) }
                                else if s.useless { Tag(text: "Souvent inutile", color: Palette.warning) }
                                if s.kind == .daemon { Tag(text: "Mot de passe demandé", color: Palette.blue) }
                            }
                            Muted(s.detail, size: 11).lineLimit(1)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(get: { s.enabled }, set: { on in model.setStartup([s], enabled: on) }))
                            .toggleStyle(SwitchToggleStyle(tint: Palette.accent))
                            .labelsHidden()
                    }
                }
                .opacity(s.enabled ? 1 : 0.7)
            }
            if model.startup.isEmpty { GlassCard { Muted("Aucun élément au démarrage.") } }
            GlassCard(padding: 14) {
                HStack(spacing: 12) {
                    Muted("Un programme désactivé ici ne se lance plus, même si son interrupteur reste allumé dans les réglages de macOS : seul l'utilisateur peut basculer ces interrupteurs. Au redémarrage suivant, OptiMac mesure le temps gagné et signale les programmes qui se sont réactivés tout seuls.", size: 11.5)
                    Spacer()
                    Button("Ouvrir les réglages de macOS") {
                        Links.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                    }
                    .buttonStyle(GlassButtonStyle())
                }
            }
        }
    }

    // MARK: Extensions

    private var extensionsTab: some View {
        VStack(spacing: 8) {
            if model.extensions.isEmpty { GlassCard { Muted("Aucune extension trouvée.") } }
            else {
                HStack(spacing: 8) {
                    let all = model.selectedExtensions.count == model.extensions.count
                    Button(all ? "Tout désélectionner" : "Tout sélectionner") {
                        model.selectedExtensions = all ? [] : Set(model.extensions.map(\.id))
                    }
                    .buttonStyle(GlassButtonStyle())
                    Muted("\(model.selectedExtensions.count) sélectionnée(s)", size: 12)
                    Spacer()
                    Button("Supprimer la sélection") {
                        if Confirm.ask("Supprimer \(model.selectedExtensions.count) extension(s) ?", "Elles seront retirées de vos navigateurs.", ok: "Supprimer", danger: true) {
                            model.removeSelectedExtensions()
                        }
                    }
                    .buttonStyle(GlassButtonStyle(danger: true))
                    .disabled(model.selectedExtensions.isEmpty)
                }
            }
            ForEach(model.extensions) { e in
                GlassCard(padding: 12) {
                    HStack(spacing: 12) {
                        Button(action: {
                            if model.selectedExtensions.contains(e.id) { model.selectedExtensions.remove(e.id) } else { model.selectedExtensions.insert(e.id) }
                        }) { CheckCircle(on: model.selectedExtensions.contains(e.id)) }.buttonStyle(PlainHover())
                        IconBubble(symbol: e.fake ? "exclamationmark.triangle.fill" : "puzzlepiece.fill",
                                   color: e.fake ? Palette.danger : Palette.purple, size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Strong(e.name, size: 13.5)
                                if e.warning != nil { Tag(text: e.fake ? "À supprimer" : "À vérifier", color: e.fake ? Palette.danger : Palette.warning) }
                            }
                            Muted(e.warning.map { e.browser + " · " + $0 } ?? e.browser, size: 11.5)
                        }
                        Spacer()
                        Button("Supprimer") {
                            if Confirm.ask("Supprimer l'extension \(e.name) ?", "Elle sera retirée de \(e.browser).", ok: "Supprimer", danger: true) {
                                model.removeExtension(e)
                            }
                        }
                        .buttonStyle(GlassButtonStyle(danger: true))
                    }
                }
            }
        }
    }
}

enum AppSort: String, CaseIterable, Identifiable {
    case size, name, unused
    var id: String { rawValue }
    var title: String {
        switch self {
        case .size: return "Les plus grosses d'abord"
        case .name: return "Par nom"
        case .unused: return "Les moins utilisées d'abord"
        }
    }
}

struct AppRow: View {
    @EnvironmentObject var license: LicenseManager
    @Environment(\.palette) private var p
    let app: AppItem
    let on: Bool
    /// Taille de la plus grosse application affichée (pour la barre de proportion).
    let biggest: Int64
    let toggle: () -> Void
    let uninstall: () -> Void
    let force: () -> Void
    @State private var hover = false
    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggle) { CheckCircle(on: on) }.buttonStyle(PlainHover())
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 36, height: 36)
                .rotation3DEffect(.degrees(hover ? 14 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Strong(app.name, size: 13.5)
                    if app.runningInMenuBar { Tag(text: "Barre des menus", color: Palette.warning) }
                    if app.isAppStore { Tag(text: "App Store", color: Palette.blue) }
                }
                Muted("Version \(app.version.isEmpty ? "—" : app.version) · \(Fmt.ago(app.lastUsed))", size: 11.5)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(Fmt.bytes(app.size)).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundColor(p.text)
                GlowBar(value: biggest > 0 ? Double(app.size) / Double(biggest) : 0, height: 4).frame(width: 90)
            }
            Button("Désinstaller", action: uninstall).buttonStyle(GlassButtonStyle())
            Button(action: force) {
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill")
                    Text("Forcer")
                }
            }
            .buttonStyle(GlassButtonStyle(danger: true))
            .help(license.isPremium ? "Suppression forcée" : "Suppression forcée (Premium)")
        }
        .padding(12)
        .background(GlassBackground(radius: 16, tint: on || hover ? Palette.accent : nil))
        .onHover { hover = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hover)
    }
}
