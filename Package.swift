// swift-tools-version:5.9
import PackageDescription

// Tweakaroo: a personal Mac customizer. One Swift package, no outside libraries:
// everything it uses comes with macOS.
let package = Package(
    name: "Tweakaroo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Tweakaroo", path: "Sources/Tweakaroo"),
        .testTarget(name: "TweakarooTests", dependencies: ["Tweakaroo"], path: "Tests/TweakarooTests"),
    ]
)
