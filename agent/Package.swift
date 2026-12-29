// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "AgentVirtuel", platforms: [.macOS(.v11)], targets: [
    .executableTarget(name: "AgentVirtuel", path: "Sources/AgentVirtuel", linkerSettings: [
        .linkedFramework("WebKit"), .linkedFramework("CoreAudio"), .linkedFramework("Carbon"), .linkedFramework("ServiceManagement"), .linkedFramework("PDFKit")])
])
