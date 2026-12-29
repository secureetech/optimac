import SwiftUI

/// Essai Premium de 5 jours : e-mail obligatoire, téléphone facultatif.
/// Utilisé au premier lancement et dans la fenêtre « Essai gratuit ».
struct TrialForm: View {
    @EnvironmentObject var model: Model
    @EnvironmentObject var license: LicenseManager
    @Environment(\.palette) private var p
    // Mêmes coordonnées que « Écrire au support » : elles ne sont saisies qu'une fois.
    @AppStorage("support.email") private var email = ""
    @AppStorage("support.tel") private var phone = ""
    @State private var error: String?
    let laterTitle: String
    let onLater: () -> Void
    let onStarted: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            IconBubble(symbol: "gift.fill", color: Palette.accent, size: 64)
            VStack(spacing: 6) {
                Text("5 jours de Premium offerts").font(.system(size: 26, weight: .heavy, design: .rounded)).foregroundColor(p.text)
                Muted("Nettoyage sans limite, suppression des menaces et réparation des navigateurs. Sans carte bancaire : l'essai s'arrête tout seul.", size: 13.5)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                field("Votre adresse e-mail", placeholder: "nom@exemple.fr", $email)
                field("Votre téléphone (facultatif)", placeholder: "06 12 34 56 78", $phone)
                Muted("Si vous laissez votre numéro, SecureeTech peut vous appeler au sujet d'OptiMac.", size: 11.5)
            }
            if let error {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Palette.warning)
                    Text(error).font(.system(size: 12.5, weight: .semibold)).foregroundColor(p.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(license.busy ? "Activation…" : "Démarrer mon essai gratuit") { start() }
                .buttonStyle(PrimaryButtonStyle(large: true))
                .disabled(license.busy)
            Button(laterTitle) { onLater() }.buttonStyle(GlassButtonStyle())
        }
        .frame(maxWidth: .infinity)
    }

    private func start() {
        let tel = phone.trimmingCharacters(in: .whitespaces)
        guard Support.isEmail(email) else { error = "Indiquez une adresse e-mail valide."; return }
        guard tel.isEmpty || Support.isPhone(tel) else { error = "Vérifiez votre numéro de téléphone, ou laissez la case vide."; return }
        error = nil
        Task {
            error = await license.startTrial(email: email, phone: tel)
            if error == nil {
                Sound.success.play()
                model.notify("Essai Premium activé pour \(license.daysLeft ?? 5) jours")
                onStarted()
            }
        }
    }

    private func field(_ title: String, placeholder: String, _ b: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundColor(p.text)
            TextField(placeholder, text: b)
                .textFieldStyle(PlainTextFieldStyle())
                .font(.system(size: 14))
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(GlassBackground(radius: 12))
        }
    }
}

struct TrialSheet: View {
    @EnvironmentObject var model: Model
    var body: some View {
        Modal(width: 500, onClose: { model.showTrial = false }) {
            TrialForm(laterTitle: "Acheter ou entrer une clé", onLater: {
                model.showTrial = false
                model.premiumFeature = nil
                model.showPremium = true
            }, onStarted: { model.showTrial = false })
        }
    }
}
