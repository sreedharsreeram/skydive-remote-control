// swift-tools-version: 5.10
import PackageDescription
let package = Package(
    name: "SkydiveRemote",
    platforms: [.macOS("26.0")],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.80.0")
    ],
    targets: [
        .executableTarget(name: "Remote", dependencies: [
            .product(name: "NIOPosix", package: "swift-nio"),
            .product(name: "NIOWebSocket", package: "swift-nio"),
            .product(name: "NIOHTTP1", package: "swift-nio")
        ], resources: [.copy("Web")]),
    ]
)
