// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "NahWegServer",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../NahWegKit"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
        .package(url: "https://github.com/swift-server-community/APNSwift.git", from: "8.0.0"),
        .package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.6.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0" ..< "6.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "NahWegServer",
            dependencies: [
                "NahWegKit",
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "APNS", package: "APNSwift"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
        .testTarget(
            name: "NahWegServerTests",
            dependencies: [
                "NahWegServer",
                .product(name: "HummingbirdTesting", package: "hummingbird"),
                .product(name: "APNSTestServer", package: "APNSwift"),
            ]
        ),
    ]
)
