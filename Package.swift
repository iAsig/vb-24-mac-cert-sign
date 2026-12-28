// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "VB24Sign",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "VB24SignCore"),
        .executableTarget(name: "VB24Sign", dependencies: ["VB24SignCore"]),
        .testTarget(name: "VB24SignCoreTests", dependencies: ["VB24SignCore"]),
    ]
)
