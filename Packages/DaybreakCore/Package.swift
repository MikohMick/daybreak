// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DaybreakCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DaybreakCore", targets: ["DaybreakCore"]),
        .executable(name: "daybreak-cli", targets: ["daybreak-cli"]),
    ],
    targets: [
        .target(name: "DaybreakCore"),
        .executableTarget(name: "daybreak-cli", dependencies: ["DaybreakCore"]),
        .testTarget(name: "DaybreakCoreTests", dependencies: ["DaybreakCore"], resources: [.copy("Fixtures")]),
    ]
)
