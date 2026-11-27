// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "SluglineKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SluglineKit", targets: ["SluglineKit"]),
    ],
    targets: [
        // The parser runs on every keystroke; keep it optimized even in Debug builds
        // (what you get from Xcode's ⌘R), where unoptimized Swift is ~5–10× slower.
        .target(name: "SluglineKit", swiftSettings: [.unsafeFlags(["-O"])]),
        .testTarget(name: "SluglineKitTests", dependencies: ["SluglineKit"]),
    ]
)
