// swift-tools-version: 5.9
import PackageDescription

// The contract between the app and its edition (see Sources/EditionKit/Edition.swift).
// Public and free of any store or purchase code: it only describes where an
// edition may plug into the app.
let package = Package(
    name: "EditionKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "EditionKit", targets: ["EditionKit"])
    ],
    targets: [
        .target(name: "EditionKit"),
        .testTarget(name: "EditionKitTests", dependencies: ["EditionKit"])
    ]
)
