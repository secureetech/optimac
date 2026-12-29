import SwiftUI
import AppKit

/// Les autres logiciels SecureeTech, sur l'accueil (29/12/2026).
struct SuiteApp: Identifiable {
    let id: String
    let name: String
    let detail: String
    /// Identifiant de l'application Mac, ou nil si le logiciel n'existe pas sur Mac.
    let bundleID: String?
    /// Bouton affiché tant que le logiciel n'est pas installé.
    let button: String
    let link: String

    static let all = [
        SuiteApp(id: "agent", name: "Agent virtuel", detail: "Trouve la panne et vous guide : imprimante, Internet, mails.",
                 bundleID: "com.secureetech.agent", button: "Télécharger", link: "https://api.secureetech.com/v1/agent/download?os=mac"),
        SuiteApp(id: "pdf", name: "SecureeTech PDF", detail: "Lit, modifie, remplit et signe vos PDF.",
                 bundleID: "com.secureetech.pdf", button: "Télécharger", link: "https://api.secureetech.com/v1/pdf/download?os=mac"),
        SuiteApp(id: "recovery", name: "SecureeTech Recovery", detail: "Retrouve les fichiers effacés. Pour PC Windows.",
                 bundleID: nil, button: "Découvrir", link: "https://secureetech.com/secureetech-recovery/?utm_source=optimac&utm_medium=logiciel"),
        SuiteApp(id: "optiphone", name: "OptiPhone", detail: "Nettoie et protège votre téléphone Android.",
                 bundleID: nil, button: "Découvrir", link: "https://secureetech.com/optiphone/?utm_source=optimac&utm_medium=logiciel")
    ]

    var installed: URL? { bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } }

    var icon: NSImage? {
        Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "suite").flatMap { NSImage(contentsOf: $0) }
    }
}

struct SuiteRow: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Strong("Les autres logiciels SecureeTech")
            HStack(spacing: 12) {
                ForEach(SuiteApp.all) { SuiteCard(app: $0) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SuiteCard: View {
    @EnvironmentObject var model: Model
    @Environment(\.palette) private var p
    let app: SuiteApp
    @State private var installed: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                if let i = app.icon {
                    Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).frame(width: 30, height: 30)
                } else {
                    IconBubble(symbol: "iphone", color: Palette.accent, size: 30)
                }
                Text(app.name).font(.system(size: 13, weight: .bold)).foregroundColor(p.text)
                    .lineLimit(2).minimumScaleFactor(0.85)
            }
            .frame(height: 32)
            Muted(app.detail, size: 11.5).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: open) {
                HStack(spacing: 5) {
                    Text(installed == nil ? app.button : "Ouvrir")
                    Image(systemName: installed == nil ? (app.bundleID == nil ? "arrow.up.right" : "arrow.down.circle.fill") : "checkmark.circle.fill")
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(p.accentText)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainHover())
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlassBackground(radius: 18))
        .onAppear { installed = app.installed }
    }

    private func open() {
        // Relu au clic : le logiciel a pu être installé entre-temps.
        installed = app.installed
        if let url = installed {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        } else if let u = URL(string: app.link) {
            Links.open(u)
            if app.bundleID != nil { model.notify("Le téléchargement de \(app.name) démarre dans votre navigateur") }
        }
    }
}
