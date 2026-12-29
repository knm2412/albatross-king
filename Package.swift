// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PinHigh",
    platforms: [.macOS(.v14)],
    targets: [
        // The golf itself: courses, ball flight, swing, scoring and the link between Macs. No UI, so it can be tested anywhere.
        .target(name: "GolfCore", exclude: ["Resources"]),
        .executableTarget(name: "PinHigh", dependencies: ["GolfCore"], resources: [.copy("Resources/Shaders.metal"), .copy("Resources/cards"), .copy("Resources/air"), .copy("Resources/clubs")]),
        // Command Line Tools ship without XCTest, so tests are a plain executable.
        .executableTarget(name: "SelfTest", dependencies: ["GolfCore"]),
    ]
)
