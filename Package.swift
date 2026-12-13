// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ApexControl",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ApexControl", targets: ["ApexControl"]),
        .executable(name: "apexctl", targets: ["apexctl"])
    ],
    targets: [
        .target(name: "ApexKit"),
        .executableTarget(name: "ApexControl", dependencies: ["ApexKit"]),
        .executableTarget(name: "apexctl", dependencies: ["ApexKit"]),
        .testTarget(name: "ApexKitTests", dependencies: ["ApexKit"])
    ],
    swiftLanguageModes: [.v5]
)
