// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "NahWegKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "NahWegKit", targets: ["NahWegKit"])],
    targets: [
        .target(name: "NahWegKit", swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]),
        .testTarget(name: "NahWegKitTests", dependencies: ["NahWegKit"]),
    ]
)
