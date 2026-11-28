// swift-tools-version:5.9
// Lets CI run the pure-Swift unit tests (Archive/NASA/Jellyfin parsing, subtitles, stream picking) with `swift test`.
// The iOS app itself is built by XcodeGen + xcodebuild.
import PackageDescription

let package = Package(
    name: "ReelFreeCore",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "ReelFreeCore", path: "Shared/Core"),
        .executableTarget(name: "reelfree-probe", dependencies: ["ReelFreeCore"], path: "Probe"),
        .testTarget(name: "ReelFreeCoreTests", dependencies: ["ReelFreeCore"], path: "Tests/ReelFreeCoreTests",
                    resources: [.copy("Fixtures")]),
    ]
)
