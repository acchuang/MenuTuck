// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MenuTuck",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(
            name: "MenuTuck",
            path: "Sources/MenuTuck"
        ),
        .testTarget(
            name: "MenuTuckTests",
            dependencies: ["MenuTuck"],
            path: "Tests/MenuTuckTests"
        )
    ]
)
