// swift-tools-version: 6.0
import PackageDescription

// The app compiles these same files directly. Tests need no devices or Music permissions.
let package = Package(
    name: "Kilohertz",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "Switching", path: "Kilohertz/Logic"),
        .executableTarget(name: "PlaybackTest", path: "Tools/PlaybackTest",
                          resources: [.copy("Music.applescript")]),
        .testTarget(name: "SwitchingTests", dependencies: ["Switching", "PlaybackTest"], path: "Tests")
    ]
)
