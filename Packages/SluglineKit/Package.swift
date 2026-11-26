// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "SluglineKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SluglineKit", targets: ["SluglineKit"]),
    ],
    targets: [
        .target(name: "SluglineKit"),
        .testTarget(name: "SluglineKitTests", dependencies: ["SluglineKit"]),
    ]
)
