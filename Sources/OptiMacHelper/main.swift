import Foundation
import Security
import OptiMacHelperShared

/// Assistant système d'OptiMac : tourne en root (lancé par launchd à la demande),
/// n'accepte que les connexions d'OptiMac signé ELITE ASSISTANCE SL.
final class Helper: NSObject, OptiMacHelperProtocol {
    func version(reply: @escaping (String) -> Void) { reply(HelperInfo.version) }

    func run(_ commands: [String], reply: @escaping (Int32, String) -> Void) {
        var status: Int32 = 0, log = ""
        for c in commands {
            guard CommandPolicy.allowed(c) else { status = 2; log += "Refusé : \(c)\n"; continue }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", c]
            p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
            let err = Pipe()
            p.standardOutput = FileHandle.nullDevice
            p.standardError = err
            do { try p.run() } catch { log += "\(c) : \(error)\n"; continue }
            let data = err.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            if p.terminationStatus != 0 { log += String(decoding: data, as: UTF8.self) }
        }
        reply(status, log)
    }

    func update(from path: String, reply: @escaping (Bool, String) -> Void) {
        var code: SecStaticCode?, req: SecRequirement?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code = code,
              SecRequirementCreateWithString(HelperInfo.helperRequirement as CFString, [], &req) == errSecSuccess,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), req) == errSecSuccess else {
            reply(false, "Signature de la nouvelle version refusée"); return
        }
        let dest = "/Library/PrivilegedHelperTools/\(HelperInfo.label)", tmp = dest + ".nouveau"
        let fm = FileManager.default
        try? fm.removeItem(atPath: tmp)
        do {
            try fm.copyItem(atPath: path, toPath: tmp)
            try fm.setAttributes([.posixPermissions: 0o544, .ownerAccountID: 0, .groupOwnerAccountID: 0], ofItemAtPath: tmp)
            _ = try fm.replaceItemAt(URL(fileURLWithPath: dest), withItemAt: URL(fileURLWithPath: tmp))
        } catch { reply(false, "\(error)"); return }
        reply(true, "")
        // launchd relancera la nouvelle version à la prochaine demande d'OptiMac
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) }
    }
}

final class Listener: NSObject, NSXPCListenerDelegate {
    /// Vérifie, par le jeton d'audit de la connexion, que c'est bien OptiMac signé par ELITE ASSISTANCE SL.
    private func trusted(_ c: NSXPCConnection) -> Bool {
        guard let value = c.value(forKey: "auditToken") as? NSValue else { return false }
        var token = audit_token_t()
        value.getValue(&token)
        let data = withUnsafeBytes(of: &token) { Data($0) }
        var code: SecCode?, req: SecRequirement?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: data] as CFDictionary, [], &code) == errSecSuccess,
              let code = code,
              SecRequirementCreateWithString(HelperInfo.clientRequirement as CFString, [], &req) == errSecSuccess else { return false }
        return SecCodeCheckValidity(code, [], req) == errSecSuccess
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection c: NSXPCConnection) -> Bool {
        guard trusted(c) else { return false }
        if #available(macOS 13, *) { c.setCodeSigningRequirement(HelperInfo.clientRequirement) }
        c.exportedInterface = NSXPCInterface(with: OptiMacHelperProtocol.self)
        c.exportedObject = Helper()
        c.resume()
        return true
    }
}

let delegate = Listener()
let listener = NSXPCListener(machServiceName: HelperInfo.label)
listener.delegate = delegate
listener.resume()
RunLoop.main.run()
