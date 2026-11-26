// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Wallflow",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Wallflow", targets: ["Wallflow"]),
        .executable(name: "wallflow-probe", targets: ["WallflowProbe"]),
    ],
    targets: [
        .target(name: "WallflowCore"),
        .executableTarget(name: "Wallflow", dependencies: ["WallflowCore"]),
        .executableTarget(name: "WallflowProbe", dependencies: ["WallflowCore"]),
        .testTarget(name: "WallflowCoreTests", dependencies: ["WallflowCore"],
                    resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v5]
)
