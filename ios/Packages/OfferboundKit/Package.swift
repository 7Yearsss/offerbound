// swift-tools-version: 6.0
// Plain Swift: models and rules with no UIKit / SwiftUI, so the tests run on Linux CI (docs/06-ios.md).
import PackageDescription

let package = Package(
    name: "OfferboundKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "OfferboundCore", targets: ["OfferboundCore"]),
    ],
    targets: [
        .target(name: "OfferboundCore", resources: [.copy("Resources/content.json")]),
        .testTarget(name: "OfferboundCoreTests", dependencies: ["OfferboundCore"]),
    ]
)
