// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "GlobalEQ",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(
            name: "GlobalEQ",
            path: "Sources/GlobalEQ",
            swiftSettings: [.unsafeFlags(["-Ounchecked"], .when(configuration: .release))]
        )
    ]
)
