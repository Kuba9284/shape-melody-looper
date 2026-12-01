// swift-tools-version: 5.9
// SMLCore is pure Swift (Foundation only): RNG, layout generator, onset detector, settings model.
// It builds and tests on macOS and Linux, so parity with the web version runs in CI without a simulator.
// The app target (ios/App) is built by Xcode through project.yml (XcodeGen) and links this package.
import PackageDescription

let package = Package(
    name: "ShapeMelodyCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "SMLCore", targets: ["SMLCore"])],
    targets: [
        .target(name: "SMLCore", path: "Sources/SMLCore"),
        .testTarget(name: "SMLCoreTests", dependencies: ["SMLCore"], path: "Tests/SMLCoreTests"),
    ]
)
