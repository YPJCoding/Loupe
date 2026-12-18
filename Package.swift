// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Loupe",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "Loupe", targets: ["Loupe"])],
    targets: [
        .target(name: "LoupeCore"),
        .executableTarget(name: "Loupe", dependencies: ["LoupeCore"]),
        .testTarget(name: "LoupeTests", dependencies: ["LoupeCore"])
    ],
    swiftLanguageModes: [.v6]
)
