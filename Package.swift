// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Perchy",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Auto-updates. Pinned exactly; bump deliberately after checking release notes.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "Perchy",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Perchy",
            // The app bundle ships Sparkle.framework in Contents/Frameworks (see scripts/build.sh).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "PerchyTests", dependencies: ["Perchy"], path: "Tests/PerchyTests"),
    ]
)
