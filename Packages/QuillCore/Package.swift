// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "QuillCore",
    platforms: [.macOS(.v26)],
    products: [.library(name: "QuillCore", targets: ["QuillCore"])],
    targets: [
        .target(name: "QuillCore"),
        .testTarget(name: "QuillCoreTests", dependencies: ["QuillCore"])
    ]
)
