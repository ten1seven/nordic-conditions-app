// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "NordicConditions",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "NordicConditions", targets: ["NordicConditions"]),
        .executable(name: "nordic-check", targets: ["nordic-check"]),
    ],
    dependencies: [
        // Auto-updates, as in the other menubar apps.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        // Data sources, parsers and models. No UI.
        .target(name: "NordicCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        // The menubar app.
        .executableTarget(
            name: "NordicConditions",
            dependencies: ["NordicCore", .product(name: "Sparkle", package: "Sparkle")],
            swiftSettings: [.swiftLanguageMode(.v5)],
            // Sparkle.framework is copied into Contents/Frameworks by scripts/build-app.sh.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        // Command-line tool for checking the scrapers without launching the app.
        .executableTarget(
            name: "nordic-check",
            dependencies: ["NordicCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "NordicCoreTests", dependencies: ["NordicCore"]),
    ]
)
