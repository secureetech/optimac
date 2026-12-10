import Foundation
import SafariServices

/// Extension Safari « SecureeTech Protection », livrée dans OptiMac.app/Contents/PlugIns :
/// pubs, bannières cookies, liens frauduleux et sites de prise en main à distance.
enum SafariProtection {
    static let extensionID = "com.secureetech.optimac.Extension"

    /// L'extension est-elle livrée avec cette copie d'OptiMac ?
    static var bundled: Bool {
        FileManager.default.fileExists(atPath: Bundle.main.bundlePath + "/Contents/PlugIns/SecureeTech Protection.appex")
    }

    /// true = activée dans Safari, false = pas encore activée, nil = état inconnu (Safari ne la connaît pas encore).
    static func state(_ done: @escaping (Bool?) -> Void) {
        guard bundled else { done(nil); return }
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: extensionID) { st, err in
            DispatchQueue.main.async { done(err == nil ? (st?.isEnabled ?? false) : nil) }
        }
    }

    /// Ouvre Safari directement sur le réglage de l'extension, pour la cocher.
    static func openSettings(_ done: @escaping () -> Void) {
        SFSafariApplication.showPreferencesForExtension(withIdentifier: extensionID) { _ in
            DispatchQueue.main.async { done() }
        }
    }
}
