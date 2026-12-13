import SwiftUI
import AppKit
import Combine

// MARK: - Paramètres

struct SettingsView: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var license: LicenseManager
    @EnvironmentObject var updater: Updater
    @Environment(\.palette) private var p
    @State private var key = ""
    @State private var legal: LegalDoc?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SectionTitle(title: "Paramètres").appear(0)

                // Licence
                GlassCard(tint: Palette.accent) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            IconBubble(symbol: "crown.fill", color: Palette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Strong(license.statusLabel, size: 16)
                                if let e = license.expiresAt, license.isPremium {
                                    Muted("Valable jusqu'au \(Fmt.date(e))\(license.keyPrefix.map { " · clé \($0)…" } ?? "")")
                                } else {
                                    Muted("Activez Premium avec votre clé de licence SecureeTech (ST-XXXX-XXXX-XXXX).")
                                }
                            }
                            Spacer()
                            if license.isPremium && !license.isTrial {
                                Button("Libérer ce Mac") {
                                    if Confirm.ask("Libérer ce Mac ?", "La licence pourra être utilisée sur un autre ordinateur. Ce Mac repassera en version gratuite.", ok: "Libérer") {
                                        Task { await license.deactivate() }
                                    }
                                }
                                .buttonStyle(GlassButtonStyle())
                            }
                        }
                        if !license.isPremium || license.isTrial {
                            HStack(spacing: 8) {
                                TextField("ST-XXXX-XXXX-XXXX", text: $key)
                                    .textFieldStyle(PlainTextFieldStyle())
                                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 12).padding(.vertical, 9)
                                    .background(GlassBackground(radius: 12))
                                Button(license.busy ? "Activation…" : "Activer") {
                                    Task { if await license.activate(key: key) { key = "" } }
                                }
                                .buttonStyle(PrimaryButtonStyle())
                                .disabled(key.count < 8 || license.busy)
                                Button("Acheter") { model.premiumFeature = nil; model.showPremium = true }.buttonStyle(GlassButtonStyle())
                            }
                        }
                        if let m = license.message { Muted(m) }
                        if let w = license.warning { Tag(text: w, color: Palette.warning) }
                    }
                }
                .appear(1)

                // Apparence
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Strong("Apparence")
                        row("Thème") {
                            Picker("", selection: $settings.appearance) {
                                ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(SegmentedPickerStyle())
                            .frame(width: 280)
                        }
                        row("Taille du texte") {
                            Picker("", selection: $settings.textSize) {
                                ForEach(TextSize.allCases) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(SegmentedPickerStyle())
                            .frame(width: 280)
                        }
                    }
                }
                .appear(2)

                // Démarrage et automatisme
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Strong("Démarrage et automatismes")
                        toggle("Garder OptiMac toujours actif (démarrage du Mac, relance automatique)", $settings.launchAtLogin)
                        HStack {
                            Muted("OptiMac démarre sans fenêtre, près de l'horloge. Fermer ou quitter ne coupe pas la protection.", size: 11.5)
                            Spacer()
                            Button("Arrêter complètement OptiMac") {
                                if Confirm.ask("Arrêter complètement OptiMac ?", "La protection, les alertes et le nettoyage automatique s'arrêtent jusqu'au prochain démarrage du Mac.", ok: "Arrêter", danger: true) {
                                    (NSApp.delegate as? AppDelegate)?.quitCompletely()
                                }
                            }
                            .buttonStyle(GlassButtonStyle(danger: true))
                        }
                        toggle("Vérification de sécurité chaque semaine", $settings.weeklyCheck)
                        row("Nettoyage automatique") {
                            HStack(spacing: 6) {
                                if !license.isPremium { PremiumTag() }
                                Picker("", selection: Binding(get: { settings.autoClean }, set: { v in
                                    if v != .off && model.needsPremium(.autoClean) { return }
                                    settings.autoClean = v
                                })) {
                                    ForEach(AutoClean.allCases) { Text($0.label).tag($0) }
                                }
                                .frame(width: 180)
                            }
                        }
                    }
                }
                .appear(3)

                // Notifications
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Strong("Notifications")
                        toggle("Fin d'un nettoyage", $settings.notifCleanDone)
                        toggle("Fin d'une analyse", $settings.notifScanDone)
                        toggle("Menaces détectées", $settings.notifThreats)
                        toggle("Conseils au démarrage", $settings.notifStartup)
                        toggle("Rappels sur ce qui peut être nettoyé (Premium)", $settings.notifPremium)
                    }
                }
                .appear(4)

                // Sons et protection contre les arnaques
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Strong("Sons et alertes")
                        toggle("Sons et vibrations de l'interface", $settings.sounds)
                        toggle("M'alerter quand un logiciel de prise en main à distance s'ouvre (anti-arnaque)", $settings.remoteAlert)
                        Muted("L'assistance SecureeTech est reconnue automatiquement et ne déclenche jamais cette alerte.", size: 11.5)
                    }
                }
                .appear(5)

                // Accès complet au disque
                GlassCard(tint: Permissions.hasFullDiskAccess ? Palette.success : Palette.warning) {
                    HStack(spacing: 12) {
                        IconBubble(symbol: Permissions.hasFullDiskAccess ? "checkmark.shield.fill" : "exclamationmark.shield.fill",
                                   color: Permissions.hasFullDiskAccess ? Palette.success : Palette.warning)
                        VStack(alignment: .leading, spacing: 2) {
                            Strong("Accès complet au disque")
                            Muted(Permissions.hasFullDiskAccess ? "Autorisé : OptiMac peut nettoyer et protéger tout le Mac."
                                  : "Non autorisé : certains dossiers (Mail, Safari, messages) ne peuvent pas être nettoyés.")
                        }
                        Spacer()
                        if !Permissions.hasFullDiskAccess {
                            Button("Autoriser") { Links.open(Links.fullDiskAccess) }.buttonStyle(PrimaryButtonStyle())
                        }
                    }
                }
                .appear(5)

                // Mise à jour + à propos
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Logo(size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Strong("OptiMac \(SystemInfo.appVersion)", size: 15)
                                Muted("Édité par H2OCONSULTING - FZCO · Dubaï, Émirats arabes unis")
                            }
                            Spacer()
                            if let v = updater.latest, let u = updater.url {
                                Button("Installer la version \(v)") { Links.open(u) }.buttonStyle(PrimaryButtonStyle()).help(updater.notes ?? "")
                            } else {
                                Button("Rechercher une mise à jour") {
                                    Task {
                                        await updater.check()
                                        if updater.latest == nil { model.notify("OptiMac est à jour") }
                                    }
                                }
                                .buttonStyle(GlassButtonStyle())
                            }
                        }
                        HStack(spacing: 8) {
                            Button("Conditions d'utilisation") { legal = .cgu }.buttonStyle(GlassButtonStyle())
                            Button("Contrat de licence") { legal = .eula }.buttonStyle(GlassButtonStyle())
                            Button("Confidentialité") { legal = .privacy }.buttonStyle(GlassButtonStyle())
                            Button("Mentions légales") { legal = .mentions }.buttonStyle(GlassButtonStyle())
                        }
                        HStack(spacing: 14) {
                            Button(action: { model.showSupport = true }) {
                                HStack(spacing: 6) { Image(systemName: "envelope.fill"); Text("Écrire au support") }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            Muted("ou directement à \(Links.email)")
                            Spacer()
                            Button("Ouvrir le journal d'erreurs") {
                                NSWorkspace.shared.open(FS.lib("Logs/OptiMac"))
                            }
                            .buttonStyle(PlainHover())
                            .font(.system(size: 11.5))
                            .foregroundColor(p.muted)
                        }
                    }
                }
                .appear(6)
            }
            .padding(26)
        }
        .sheet(item: $legal) { doc in LegalSheet(doc: doc) }
    }

    private func row<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundColor(p.text)
            Spacer()
            c()
        }
    }

    private func toggle(_ title: String, _ b: Binding<Bool>) -> some View {
        Toggle(isOn: b) {
            Text(title).font(.system(size: 13)).foregroundColor(p.text)
        }
        .toggleStyle(SwitchToggleStyle(tint: Palette.accent))
    }
}

// MARK: - Mentions légales

enum LegalDoc: String, Identifiable {
    case cgu, eula, privacy, mentions
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cgu: return "Conditions générales d'utilisation"
        case .eula: return "Contrat de licence"
        case .privacy: return "Politique de confidentialité"
        case .mentions: return "Mentions légales"
        }
    }
    var text: String {
        let editor = "H2OCONSULTING - FZCO, Dubaï, Émirats arabes unis"
        switch self {
        case .mentions:
            return """
            OptiMac est édité par \(editor).
            Marque : SecureeTech — secureetech.com
            Contact : \(Links.email) (réponse par e-mail, du lundi au vendredi).
            """
        case .cgu:
            return """
            1. Objet. OptiMac est un logiciel de nettoyage, d'optimisation et de protection pour Mac, édité par \(editor).
            2. Version gratuite. La version gratuite permet d'analyser le Mac, de nettoyer jusqu'à 500 Mo par opération et de détecter les menaces. Certaines fonctions sont réservées à la version Premium.
            3. Version Premium. La version Premium est accessible par abonnement ou par une clé de licence SecureeTech. Un essai gratuit de 5 jours est proposé au premier lancement.
            4. Précautions. OptiMac ne supprime jamais vos documents personnels sans votre confirmation. Les éléments supprimés par l'Espace disque passent par la corbeille. Une sauvegarde régulière de vos données reste recommandée.
            5. Responsabilité. Le logiciel est fourni en l'état. L'éditeur ne pourra être tenu responsable d'une perte de données résultant d'une utilisation non conforme.
            6. Droit applicable. Les présentes conditions sont régies par le droit des Émirats arabes unis, sous réserve des dispositions impératives applicables au consommateur dans son pays de résidence.
            """
        case .eula:
            return """
            \(editor) vous accorde une licence personnelle, non exclusive et non transférable d'utilisation d'OptiMac.
            Une licence Premium est valable pour le nombre de Mac indiqué lors de l'achat. Vous pouvez libérer un Mac dans les Paramètres pour utiliser la licence sur un autre.
            Il est interdit de décompiler, modifier, revendre ou redistribuer le logiciel.
            La licence prend fin automatiquement en cas de non-respect de ces conditions.
            """
        case .privacy:
            return """
            OptiMac analyse votre Mac localement : le contenu de vos fichiers n'est jamais envoyé.
            Pour la licence et les mises à jour, OptiMac envoie au serveur SecureeTech (api.secureetech.com) un identifiant anonyme de ce Mac, son nom, la version de macOS et la version d'OptiMac.
            En cas d'erreur, un rapport technique (sans donnée personnelle) peut être envoyé pour améliorer le logiciel.
            Lorsqu'une licence ou un essai est actif, le résumé des opérations d'entretien effectuées (date, type d'opération, espace libéré, nom des menaces ou des applications retirées) est transmis à SecureeTech pour établir le rapport d'intervention de son service d'assistance.
            Si vous écrivez au support depuis OptiMac, votre prénom, votre adresse e-mail et votre message sont transmis à SecureeTech uniquement pour vous répondre.
            Pour toute question ou suppression de vos données : \(Links.email).
            """
        }
    }
}

struct LegalSheet: View {
    @Environment(\.presentationMode) private var presentation
    let doc: LegalDoc
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(doc.title).font(.system(size: 20, weight: .bold, design: .rounded))
            ScrollView {
                Text(doc.text).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Fermer") { presentation.wrappedValue.dismiss() }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(26)
        .frame(width: 620, height: 480)
    }
}

// MARK: - Offre Premium

struct PremiumSheet: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var license: LicenseManager
    @Environment(\.palette) private var p
    @State private var key = ""

    private let perks: [(String, String)] = [
        ("trash.fill", "Nettoyage complet, sans limite de 500 Mo"),
        ("shield.lefthalf.fill", "Suppression et quarantaine des menaces"),
        ("globe", "Réparation des navigateurs détournés en un clic"),
        ("bolt.fill", "Suppression forcée des logiciels récalcitrants"),
        ("chart.pie.fill", "100 % des résultats : doublons, gros fichiers, photos"),
        ("clock.fill", "Nettoyage automatique et maintenance avancée"),
        ("envelope.fill", "Assistance prioritaire par e-mail")
    ]

    var body: some View {
        Modal(width: 600, onClose: { model.showPremium = false }) {
            VStack(spacing: 18) {
                Logo(size: 64)
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Text("OptiMac").font(.system(size: 28, weight: .heavy, design: .rounded)).foregroundColor(p.text)
                        PremiumTag().scaleEffect(1.3)
                    }
                    if let f = model.premiumFeature {
                        Text("« \(f.title) » fait partie de Premium.").font(.system(size: 14, weight: .semibold)).foregroundColor(Palette.accent)
                    } else {
                        Muted("Débloquez toute la puissance d'OptiMac.", size: 14)
                    }
                }
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(0..<perks.count, id: \.self) { i in
                        let perk = perks[i]
                        HStack(spacing: 10) {
                            Image(systemName: perk.0).foregroundColor(Palette.accent).frame(width: 22)
                            Text(perk.1).font(.system(size: 13.5, weight: .medium)).foregroundColor(p.text)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(GlassBackground(radius: 18))

                HStack(alignment: .top, spacing: 10) {
                    Spacer(minLength: 0)
                    offerBox(Offer.annual).frame(maxWidth: 230)
                    Spacer(minLength: 0)
                }
                Muted("Prix TTC. Licence 1 an pour 2 appareils, sans renouvellement automatique.", size: 11.5)
                    .multilineTextAlignment(.center)

                Button(action: { Offer.annual.open() }) {
                    HStack(spacing: 8) { Image(systemName: "crown.fill"); Text("Passer à Premium — \(Offer.annual.price) par an") }
                }
                .buttonStyle(PrimaryButtonStyle(large: true))

                HStack(spacing: 8) {
                    TextField("Vous avez une clé ? ST-XXXX-XXXX-XXXX", text: $key)
                        .textFieldStyle(PlainTextFieldStyle())
                        .font(.system(size: 13, design: .monospaced))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(GlassBackground(radius: 12))
                    Button(license.busy ? "…" : "Activer") {
                        Task {
                            if await license.activate(key: key) {
                                key = ""
                                model.showPremium = false
                                model.notify("Premium activé. Merci !")
                            }
                        }
                    }
                    .buttonStyle(GlassButtonStyle())
                    .disabled(key.count < 8 || license.busy)
                }
                if let m = license.message { Muted(m, size: 12).multilineTextAlignment(.center) }
                Muted("Une question ? Écrivez-nous depuis Réglages › Écrire au support, ou à \(Links.email).", size: 11.5)
            }
        }
    }

    private func offerBox(_ o: Offer) -> some View {
        Button(action: { o.open() }) {
            VStack(spacing: 4) {
                if let badge = o.badge { Tag(text: badge) } else { Tag(text: " ", color: .clear) }
                Text(o.name).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundColor(p.muted)
                Text(o.price).font(.system(size: 21, weight: .heavy, design: .rounded)).foregroundColor(p.text)
                Muted(o.period, size: 11.5)
                Text(o.detail).font(.system(size: 11, weight: .semibold)).foregroundColor(p.accentText)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12).padding(.horizontal, 8)
            .background(GlassBackground(radius: 16, tint: o.badge == nil ? nil : Palette.accent))
        }
        .buttonStyle(PlainHover())
        .tilt3D(5)
    }
}

/// Formule Premium (13/12/2026 : prix lu sur le serveur, 79,90 € par an pour 2 appareils ;
/// la clé OptiMac est une clé OptiPC, le serveur redirige vers la page de paiement du prix en cours).
struct Offer: Identifiable {
    let id: String
    let name: String
    let price: String
    let period: String
    let detail: String
    let badge: String?
    let link: String

    func open() {
        Sound.click.play()
        if let u = URL(string: link) { Links.open(u) }
    }

    static var annual: Offer {
        Offer(id: "annuel", name: "Premium", price: PrixServeur.prix, period: "TTC / an",
              detail: "Soit \(PrixServeur.parMois) par mois", badge: "2 appareils",
              link: "https://api.secureetech.com/v1/acheter/optimac?client_reference_id=src_optimac_app")
    }
    static var all: [Offer] { [annual] }
}

/// Prix public lu sur https://api.secureetech.com/v1/prix au lancement ; sans internet, le dernier reçu.
enum PrixServeur {
    private static let cle = "optimac_prix_montant"
    static var montant: Double {
        let m = UserDefaults.standard.double(forKey: cle)
        return (m > 0 && m < 2000) ? m : 79.90
    }
    private static func euros(_ v: Double) -> String { String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") + " €" }
    static var prix: String { euros(montant) }
    static var parMois: String { euros(montant / 12) }

    static func charger() {
        guard let url = URL(string: "https://api.secureetech.com/v1/prix") else { return }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("OptiMac/\(SystemInfo.appVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data = data,
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let produits = j["produits"] as? [String: Any],
                  let o = produits["optimac"] as? [String: Any],
                  let m = (o["montant"] as? NSNumber)?.doubleValue, m > 0, m < 2000 else { return }
            DispatchQueue.main.async { UserDefaults.standard.set(m, forKey: cle) }
        }.resume()
    }
}

// MARK: - Mise à jour disponible

struct UpdateSheet: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var updater: Updater
    @Environment(\.palette) private var p

    var body: some View {
        Modal(width: 500, onClose: { model.showUpdate = false }) {
            VStack(spacing: 16) {
                ZStack {
                    Orbit3D(size: 130, speed: 1.4)
                    Logo(size: 64)
                }
                .frame(height: 130)
                Text("Une nouvelle version d'OptiMac est prête")
                    .font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundColor(p.text)
                    .multilineTextAlignment(.center)
                Tag(text: "Version \(updater.latest ?? "") — vous avez la \(SystemInfo.appVersion)")
                if let n = updater.notes, !n.isEmpty {
                    Muted(n, size: 13).multilineTextAlignment(.center)
                }
                Button(action: {
                    if let u = updater.url { Links.open(u) }
                    model.showUpdate = false
                }) {
                    HStack(spacing: 8) { Image(systemName: "arrow.down.circle.fill"); Text("Télécharger la mise à jour") }
                }
                .buttonStyle(PrimaryButtonStyle(large: true))
                Muted("Ouvrez le fichier téléchargé, puis OptiMac : il s'installe tout seul à la place de l'ancienne version.", size: 11.5)
                    .multilineTextAlignment(.center)
                Button("Plus tard") { model.showUpdate = false }.buttonStyle(GlassButtonStyle())
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Écrire au support (12/12/2026 : remplace « Être rappelé », plus de numéro dans le logiciel)

struct SupportSheet: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var license: LicenseManager
    @Environment(\.palette) private var p
    // Coordonnées retenues pour le message suivant (moins de saisie)
    @AppStorage("support.prenom") private var name = ""
    @AppStorage("support.nom") private var lastName = ""
    @AppStorage("support.email") private var email = ""
    @AppStorage("support.age") private var age = ""
    @AppStorage("support.tel") private var phone = ""
    @State private var subject = ""
    @State private var message = ""
    @State private var sending = false
    @State private var result: (Bool, String)?

    private let ages: [(String, String)] = [("-18", "Moins de 18"), ("18-34", "18 – 34"), ("35-54", "35 – 54"), ("55-64", "55 – 64"), ("65+", "65 et +")]
    private let subjects: [[(String, String)]] = [
        [("Mon Mac est lent", "Mac lent"), ("Virus ou publicités", "Virus ou pubs"), ("Navigateur détourné", "Navigateur")],
        [("Ma clé Premium", "Ma licence"), ("Question sur OptiMac", "Question"), ("Autre", "Autre")]]
    private var senior: Bool { age == "55-64" || age == "65+" }
    private var phoneOK: Bool { phone.range(of: #"^\+?[\d\s.\-()]{9,20}$"#, options: .regularExpression) != nil }
    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && Support.isEmail(email) && !age.isEmpty
            && (!senior || phoneOK) && message.trimmingCharacters(in: .whitespacesAndNewlines).count >= 5
    }

    var body: some View {
        Modal(width: 520, onClose: { model.showSupport = false }) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    IconBubble(symbol: "envelope.fill", color: Palette.accent, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Écrire au support").font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundColor(p.text)
                        Muted("Un technicien SecureeTech vous répond, du lundi au vendredi.")
                    }
                }
                HStack(spacing: 10) {
                    field("Prénom", $name)
                    field("Nom (facultatif)", $lastName)
                }
                field("Votre e-mail", $email)
                Muted("Votre âge", size: 11.5)
                HStack(spacing: 6) { ForEach(ages, id: \.0) { a in pill(a.1, on: age == a.0) { age = a.0 } } }
                if senior { field("Votre numéro de téléphone", $phone) }
                Muted("Sujet", size: 11.5)
                ForEach(0..<subjects.count, id: \.self) { r in
                    HStack(spacing: 6) { ForEach(subjects[r], id: \.0) { s in pill(s.1, on: subject == s.0) { subject = s.0 } } }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Muted("Votre message", size: 11.5)
                    TextEditor(text: $message)
                        .font(.system(size: 13))
                        .frame(height: 80)
                        .padding(6)
                        .background(GlassBackground(radius: 12))
                }
                if let r = result {
                    HStack(spacing: 8) {
                        Image(systemName: r.0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundColor(r.0 ? Palette.success : Palette.warning)
                        Muted(r.1)
                    }
                } else if senior && !phone.isEmpty && !phoneOK {
                    Muted("Vérifiez votre numéro de téléphone.", size: 11.5)
                }
                HStack {
                    Muted(Links.email, size: 11)
                    Spacer()
                    Button(sending ? "Envoi…" : "Envoyer mon message") {
                        sending = true
                        Task {
                            result = await Support.send(firstName: name, lastName: lastName, email: email, age: age,
                                                        phone: senior ? phone : "", subject: subject.isEmpty ? "Autre" : subject,
                                                        message: message, premium: license.isPremium)
                            sending = false
                            if result?.0 == true {
                                message = ""
                                model.log("Message envoyé au support")
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { model.showSupport = false }
                            }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!valid || sending)
                    .opacity(valid ? 1 : 0.55)
                }
            }
        }
    }

    private func pill(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundColor(on ? .white : p.text)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(
                    Capsule().fill(on ? Palette.accent : Color.clear)
                )
                .overlay(Capsule().stroke(on ? Color.clear : p.text.opacity(0.18), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func field(_ title: String, _ b: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Muted(title, size: 11.5)
            TextField(title, text: b)
                .textFieldStyle(PlainTextFieldStyle())
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(GlassBackground(radius: 12))
        }
    }
}

// MARK: - Premier lancement

struct WelcomeSheet: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var license: LicenseManager
    @Environment(\.palette) private var p
    @State private var step = 0
    @State private var accepted = false
    @State private var hasAccess = Permissions.hasFullDiskAccess
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Modal(width: 560) {
            VStack(spacing: 18) {
                if step == 0 {
                    Logo(size: 80)
                    Text("Bienvenue dans OptiMac").font(.system(size: 28, weight: .heavy, design: .rounded)).foregroundColor(p.text)
                    Muted("Nettoyage, protection et optimisation de votre Mac, par SecureeTech.", size: 14).multilineTextAlignment(.center)
                    if license.isTrial {
                        Tag(text: "Essai Premium offert : 5 jours", color: Palette.accent).scaleEffect(1.2)
                    }
                    Toggle(isOn: $accepted) {
                        Text("J'accepte les conditions d'utilisation et le contrat de licence").font(.system(size: 12.5)).foregroundColor(p.text)
                    }
                    Button("Continuer") {
                        settings.consentAccepted = true
                        withAnimation(.spring()) { step = 1 }
                    }
                    .buttonStyle(PrimaryButtonStyle(large: true))
                    .disabled(!accepted)
                    .opacity(accepted ? 1 : 0.5)
                } else {
                    IconBubble(symbol: hasAccess ? "checkmark.shield.fill" : "lock.shield.fill", color: hasAccess ? Palette.success : Palette.accent, size: 70)
                    Text("Autorisez l'accès complet au disque").font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundColor(p.text)
                    VStack(alignment: .leading, spacing: 8) {
                        stepLine(1, "Cliquez sur « Ouvrir les réglages » ci-dessous.")
                        stepLine(2, "Cliquez sur le cadenas en bas à gauche et tapez votre mot de passe.")
                        stepLine(3, "Cochez « OptiMac » dans la liste (ou ajoutez-le avec le bouton +).")
                        stepLine(4, "Revenez ici : OptiMac le détecte tout seul.")
                    }
                    .padding(14)
                    .background(GlassBackground(radius: 16))
                    HStack(spacing: 10) {
                        if hasAccess {
                            Button("C'est parti !") { settings.welcomeShown = true }.buttonStyle(PrimaryButtonStyle(large: true))
                        } else {
                            Button("Ouvrir les réglages") { Links.open(Links.fullDiskAccess) }.buttonStyle(PrimaryButtonStyle(large: true))
                            Button("Plus tard") { settings.welcomeShown = true }.buttonStyle(GlassButtonStyle())
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .onReceive(timer) { _ in
            if step == 1 { hasAccess = Permissions.hasFullDiskAccess }
        }
    }

    private func stepLine(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.system(size: 12, weight: .heavy)).foregroundColor(.white)
                .frame(width: 22, height: 22).background(Circle().fill(Palette.accent))
            Text(t).font(.system(size: 13)).foregroundColor(p.text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
