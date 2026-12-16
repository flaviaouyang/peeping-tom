// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PeepingTom",
    platforms: [.macOS(.v15)],
    // On its own line: Dependabot misreads the version when the closing bracket follows it.
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0")
    ],
    targets: [
        .target(name: "PeepingTomCore"),
        .executableTarget(
            name: "PeepingTom",
            dependencies: ["PeepingTomCore", .product(name: "Sparkle", package: "Sparkle")],
            resources: [.copy("Fonts"), .copy("SceneArt")],
            // The app bundle keeps Sparkle in Contents/Frameworks, where scripts/bundle.sh copies it.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .executableTarget(name: "ptom", dependencies: ["PeepingTomCore"]),
        .testTarget(name: "PeepingTomCoreTests", dependencies: ["PeepingTomCore"]),
        .testTarget(name: "PeepingTomTests", dependencies: ["PeepingTom"]),
    ]
)
