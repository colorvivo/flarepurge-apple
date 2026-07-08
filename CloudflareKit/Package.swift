// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CloudflareKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "CloudflareKit", targets: ["CloudflareKit"])
    ],
    targets: [
        .target(
            name: "CloudflareKit",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "CloudflareKitTests",
            dependencies: ["CloudflareKit"],
            resources: [
                .copy("Fixtures")
            ]
        )
    ]
)
