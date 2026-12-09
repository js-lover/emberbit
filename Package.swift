// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Emberbit",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Auto-updates. Pinned exactly; bump deliberately after checking release notes.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "Emberbit",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Emberbit",
            // The app bundle ships Sparkle.framework in Contents/Frameworks (see scripts/build.sh).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "EmberbitTests", dependencies: ["Emberbit"], path: "Tests/EmberbitTests"),
    ]
)
