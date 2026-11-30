// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CodeWharf",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LauncherCore"),
        .executableTarget(name: "CodeWharf", dependencies: ["LauncherCore"]),
        // Assert-based checks for the core logic; XCTest is not available with Command Line Tools only.
        .executableTarget(name: "SelfTest", dependencies: ["LauncherCore"]),
    ]
)
