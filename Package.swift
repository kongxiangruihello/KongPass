// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "KongPass", platforms: [.macOS("15.0")], targets: [
    .target(name: "VaultCore"),
    .executableTarget(name: "KongPass", dependencies: ["VaultCore"]),
    .executableTarget(name: "KongPassBridge", dependencies: ["VaultCore"]),
    .testTarget(name: "VaultTests", dependencies: ["VaultCore"])
])
