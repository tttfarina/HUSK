// swift-tools-version: 5.9
import PackageDescription

// Logic and data model of the app, free of any UI so it can be tested alone.
// macOS 14 is declared only so `swift test` can run on a Mac without a simulator.
let package = Package(
    name: "CaptureCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CaptureCore", targets: ["CaptureCore"]),
        .library(name: "ProfileCore", targets: ["ProfileCore"])
    ],
    targets: [
        .target(name: "CaptureCore"),
        .testTarget(name: "CaptureCoreTests", dependencies: ["CaptureCore"]),
        .target(name: "ProfileCore"),
        .testTarget(name: "ProfileCoreTests", dependencies: ["ProfileCore"])
    ]
)
