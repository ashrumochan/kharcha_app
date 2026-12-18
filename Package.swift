// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Kharcha",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "KharchaCore", targets: ["KharchaCore"])
    ],
    targets: [
        .target(name: "KharchaCore"),
        .testTarget(
            name: "KharchaCoreTests",
            dependencies: ["KharchaCore"]
        )
    ]
)
