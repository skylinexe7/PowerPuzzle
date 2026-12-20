// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PowerPuzzle",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PowerPuzzle", targets: ["PowerPuzzle"]),
        .executable(name: "powerpuzzle-helper", targets: ["PowerPuzzleHelper"]),
        .executable(name: "PowerPuzzleWatchdog", targets: ["PowerPuzzleWatchdog"]),
        .library(name: "PowerPuzzleCore", targets: ["PowerPuzzleCore"]),
        .executable(name: "PowerPuzzleSelfTest", targets: ["PowerPuzzleSelfTest"])
    ],
    targets: [
        .target(
            name: "PowerPuzzleCore",
            path: "Sources/PowerPuzzleCore",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "PowerPuzzle",
            dependencies: ["PowerPuzzleCore"],
            path: "Sources/PowerPuzzle"
        ),
        .executableTarget(
            name: "PowerPuzzleHelper",
            dependencies: ["PowerPuzzleCore"],
            path: "Sources/PowerPuzzleHelper"
        ),
        .executableTarget(
            name: "PowerPuzzleWatchdog",
            dependencies: ["PowerPuzzleCore"],
            path: "Sources/PowerPuzzleWatchdog"
        ),
        .executableTarget(
            name: "PowerPuzzleSelfTest",
            dependencies: ["PowerPuzzleCore"],
            path: "Sources/PowerPuzzleSelfTest"
        )
    ]
)
