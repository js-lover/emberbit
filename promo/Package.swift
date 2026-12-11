// swift-tools-version:5.10
import PackageDescription

// Standalone renderer for Emberbit marketing visuals (banner + demo video).
// Sources/EmberbitPromo/App/* are symlinks to the real app sources, so the mascot,
// spinner verbs/spark and agent tints always match the shipping app.
let package = Package(
    name: "EmberbitPromo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "EmberbitPromo", path: "Sources/EmberbitPromo"),
    ]
)
