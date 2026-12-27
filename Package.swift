// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SomiCast",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "SomiCast"),
        .testTarget(name: "SomiCastTests", dependencies: ["SomiCast"])
    ]
)
