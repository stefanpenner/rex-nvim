// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "rex-nvim",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(name: "RexNvimCore", targets: ["RexNvimCore"]),
        .executable(name: "RexNvim", targets: ["RexNvim"]),
        .executable(name: "rex-nvim-register", targets: ["RexNvimRegister"]),
    ],
    targets: [
        .target(
            name: "RexNvimCore",
            path: "Sources/RexNvimCore"
        ),
        .executableTarget(
            name: "RexNvim",
            dependencies: ["RexNvimCore"],
            path: "Sources/RexNvim"
        ),
        .executableTarget(
            name: "RexNvimRegister",
            dependencies: ["RexNvimCore"],
            path: "Sources/RexNvimRegister"
        ),
        .testTarget(
            name: "RexNvimTests",
            dependencies: ["RexNvimCore"],
            path: "Tests/RexNvimTests"
        ),
    ]
)
