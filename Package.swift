// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NetIsland",
    platforms: [.macOS(.v26)],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        // CryptoKit is the Ed25519 engine behind UpdateManifest (Updater/).
        .target(name: "NetIslandKit", linkerSettings: [.linkedFramework("CryptoKit")]),
        .executableTarget(
            name: "NetIsland",
            dependencies: ["NetIslandKit"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "NetIslandKitTests", dependencies: ["NetIslandKit"]),
    ]
)
