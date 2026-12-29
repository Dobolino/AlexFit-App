// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AlexFitCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "AlexFitCore", targets: ["AlexFitCore"])],
    targets: [
        .target(name: "AlexFitCore", resources: [.process("Resources")]),
        .testTarget(name: "AlexFitCoreTests", dependencies: ["AlexFitCore"], resources: [.process("Fixtures")]),
    ],
    swiftLanguageModes: [.v6]
)
