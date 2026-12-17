// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lexi",
    defaultLocalization: "uk",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Lexi", resources: [.process("Resources")]),
        .testTarget(name: "LexiTests", dependencies: ["Lexi"])
    ]
)
