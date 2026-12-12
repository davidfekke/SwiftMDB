// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "SwiftMDB",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "SwiftMDB",
            targets: ["SwiftMDB"]
        )
    ],
    targets: [
        .binaryTarget(
            name: "MDB",
            path: "Frameworks/MDB.xcframework"
        ),
        .target(
            name: "SwiftMDB",
            dependencies: ["MDB"]
        ),
        .testTarget(
            name: "SwiftMDBTests",
            dependencies: ["SwiftMDB"]
        )
    ]
)
