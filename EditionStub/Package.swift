// swift-tools-version: 5.9
import PackageDescription

// The free edition. Its library product and module are called `Edition`, the
// name the app imports; the project spec decides which package provides it.
// This one has no purchase code, no store SDK and no extra features.
let package = Package(
    name: "EditionStub",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "Edition", targets: ["Edition"])
    ],
    dependencies: [
        .package(path: "../EditionKit")
    ],
    targets: [
        .target(name: "Edition", dependencies: ["EditionKit"]),
        .testTarget(name: "EditionTests", dependencies: ["Edition", "EditionKit"])
    ]
)
