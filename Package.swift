// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "MenuTuck",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(
            name: "MenuTuck",
            path: "Sources/MenuTuck",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "MenuTuckTests",
            dependencies: ["MenuTuck"],
            path: "Tests/MenuTuckTests"
        )
    ]
)
