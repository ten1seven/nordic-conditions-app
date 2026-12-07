// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "NordicConditions",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "NordicConditions", targets: ["NordicConditions"]),
        .executable(name: "nordic-check", targets: ["nordic-check"]),
        .executable(name: "NordicWidget", targets: ["NordicWidget"]),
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
        // The desktop widget. scripts/build-app.sh packages it as Contents/PlugIns/NordicWidget.appex.
        .executableTarget(
            name: "NordicWidget",
            dependencies: ["NordicCore"],
            swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-application-extension"])],
            // Start at the system's extension entry point, as Xcode links widget extensions; starting at our own
            // main crashes in ExtensionFoundation when chronod launches the extension.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-application_extension", "-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]
        ),
        .testTarget(name: "NordicCoreTests", dependencies: ["NordicCore"]),
    ]
)
