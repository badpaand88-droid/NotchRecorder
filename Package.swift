// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NotchRecorder",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(name: "NotchRecorder"),
        .testTarget(name: "NotchRecorderTests", dependencies: ["NotchRecorder"])
    ]
)
