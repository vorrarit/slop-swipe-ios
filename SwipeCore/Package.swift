// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SwipeCore",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "SwipeCore", targets: ["SwipeCore"])],
    targets: [
        .target(name: "SwipeCore"),
        .testTarget(name: "SwipeCoreTests", dependencies: ["SwipeCore"]),
    ]
)
