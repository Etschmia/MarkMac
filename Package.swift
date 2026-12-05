// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Mark",
    platforms: [.macOS("26.0")],
    dependencies: [
        // cmark-gfm: GitHubs Markdown-Parser (Tabellen, Checklisten, Fußnoten …), als C-Bibliothek.
        .package(url: "https://github.com/swiftlang/swift-cmark.git", exact: "0.9.0"),
    ],
    targets: [
        // Reine Logik ohne UI: Rendering, Konverter, Formatierung. Vollständig getestet.
        .target(
            name: "MarkCore",
            dependencies: [
                .product(name: "cmark-gfm", package: "swift-cmark"),
                .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
            ]
        ),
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
