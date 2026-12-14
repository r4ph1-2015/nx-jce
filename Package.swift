// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NXJCE",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "NXJCE", targets: ["NXJCEApp"]),
        .executable(name: "NXJCETestRunner", targets: ["NXJCETestRunner"]),
    ],
    targets: [
        .target(
            name: "NXJCE",
            path: "Sources/NXJCE",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("Network"),
            ]
        ),
        .executableTarget(
            name: "NXJCEApp",
            dependencies: ["NXJCE"],
            path: "Sources/NXJCEApp"
        ),
        .executableTarget(
            name: "NXJCETestRunner",
            dependencies: ["NXJCE"],
            path: "Tests/NXJCETests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
