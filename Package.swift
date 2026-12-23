// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PeepingTom",
    platforms: [.macOS(.v15)],
    // Each on its own line: Dependabot misreads the version when the closing bracket follows it.
    dependencies: [
        .package(url: "https://github.com/facebook/zstd", exact: "1.6.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0"),
    ],
    targets: [
        // Reads the disk's SMART data through a macOS interface that Swift can't import.
        .target(
            name: "CDiskSMART",
            linkerSettings: [.linkedFramework("CoreFoundation"), .linkedFramework("IOKit")]),
        .target(
            name: "PeepingTomCore",
            dependencies: ["CDiskSMART", .product(name: "libzstd", package: "zstd")]),
        .executableTarget(
            name: "PeepingTom",
            dependencies: ["PeepingTomCore", .product(name: "Sparkle", package: "Sparkle")],
            resources: [.copy("Fonts"), .copy("Logos"), .copy("SceneArt")],
            // The app bundle keeps Sparkle in Contents/Frameworks, where scripts/bundle.sh copies it.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .executableTarget(name: "ptom", dependencies: ["PeepingTomCore"]),
        .testTarget(
            name: "PeepingTomCoreTests",
            dependencies: ["PeepingTomCore", .product(name: "libzstd", package: "zstd")]),
        .testTarget(name: "PeepingTomTests", dependencies: ["PeepingTom"]),
    ]
)
