// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ScreenRearrangeMac",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ScreenRearrangeMac",
            path: "Sources/ScreenRearrangeMac"
        )
    ]
)
