// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "OpenDTXCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "OpenDTXCore", targets: ["OpenDTXCore"])
    ],
    targets: [
        .target(name: "OpenDTXCore"),
        .testTarget(name: "OpenDTXCoreTests", dependencies: ["OpenDTXCore"])
    ]
)
