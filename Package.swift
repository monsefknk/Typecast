// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Typecast",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "typecast", targets: ["typecast"])],
    dependencies: [.package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0")],
    targets: [
        .target(name: "TypecastCore"),
        .executableTarget(name: "typecast", dependencies: ["TypecastCore", .product(name: "ArgumentParser", package: "swift-argument-parser")]),
        .testTarget(name: "TypecastCoreTests", dependencies: ["TypecastCore"]),
    ]
)
