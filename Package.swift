// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Loupe",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "Loupe", targets: ["Loupe"])],
    targets: [
        .target(name: "LoupeCore"),
        // System background + persistence layer (SQLite3 / ImageIO / AppKit monitor).
        // Kept as a library target so it can be unit-tested on its own (the executable
        // target uses top-level `main.swift` and therefore cannot be imported by tests).
        // Sources still live in the required `Sources/Loupe/Clipboard/` location.
        .target(
            name: "LoupeClipboard",
            dependencies: ["LoupeCore"],
            path: "Sources/Loupe/Clipboard",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .executableTarget(
            name: "Loupe",
            dependencies: ["LoupeCore", "LoupeClipboard"],
            exclude: ["Clipboard"],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(
            name: "LoupeTests",
            dependencies: ["LoupeCore", "LoupeClipboard"],
            linkerSettings: [.linkedLibrary("sqlite3")]
        )
    ],
    swiftLanguageModes: [.v6]
)
