// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PeepingTom",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "PeepingTomCore"),
        .executableTarget(
            name: "PeepingTom", dependencies: ["PeepingTomCore"], resources: [.copy("Fonts"), .copy("SceneArt")]),
        .executableTarget(name: "ptom", dependencies: ["PeepingTomCore"]),
        .testTarget(name: "PeepingTomCoreTests", dependencies: ["PeepingTomCore"]),
        .testTarget(name: "PeepingTomTests", dependencies: ["PeepingTom"]),
    ]
)
