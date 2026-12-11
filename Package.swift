// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OptiMac",
    platforms: [.macOS(.v11)],
    targets: [
        // Partagé entre OptiMac et son assistant système (protocole + liste des commandes autorisées)
        .target(name: "OptiMacHelperShared", path: "Sources/OptiMacHelperShared"),
        // Assistant système : installé une seule fois avec le mot de passe, il fait ensuite les actions protégées
        .executableTarget(name: "OptiMacHelper", dependencies: ["OptiMacHelperShared"], path: "Sources/OptiMacHelper"),
        .executableTarget(
            name: "OptiMac",
            dependencies: ["OptiMacHelperShared"],
            path: "Sources/OptiMac",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Security"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SafariServices"),
                // macOS 11 n'a pas encore le moteur « async/await » de Swift :
                // il est livré dans OptiMac.app/Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ]
        )
    ]
)
