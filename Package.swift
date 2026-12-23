// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Refe",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Refe", targets: ["Refe"])],
    targets: [
        .target(name: "RefeCore"),
        .executableTarget(name: "Refe", dependencies: ["RefeCore"]),
        .testTarget(name: "RefeCoreTests", dependencies: ["RefeCore"])
    ]
)
