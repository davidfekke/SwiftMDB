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
            url: "https://github.com/davidfekke/SwiftMDB/releases/download/1.0.0/MDB.xcframework.zip",
            checksum: "b34aeb1725dc3e14ba82c602735dc013b2014a7876408d61d7e2766dce309786"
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
