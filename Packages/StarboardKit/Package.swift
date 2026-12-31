// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StarboardKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "StarboardKit", targets: ["StarboardKit"]),
    ],
    targets: [
        .target(name: "StarboardKit"),
        .testTarget(
            name: "StarboardKitTests",
            dependencies: ["StarboardKit"]
        ),
    ]
)
