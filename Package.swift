// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Mark",
    platforms: [.macOS("26.0")],
    targets: [
        // Reine Logik ohne UI: Rendering, Konverter, Formatierung. Vollständig getestet.
        .target(name: "MarkCore"),
        // Die App selbst (AppKit). Ressourcen werden von build.sh ins Bündel kopiert
        // und zur Laufzeit über Bundle.main geladen.
        .executableTarget(
            name: "Mark",
            dependencies: ["MarkCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "MarkCoreTests", dependencies: ["MarkCore"]),
    ]
)
