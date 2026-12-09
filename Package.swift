// swift-tools-version:5.9
// 5.9, not 6: the app is small and single-threaded on the main actor, and the
// Swift 6 language mode's strict checks would add ceremony without catching anything here.
import PackageDescription

let package = Package(
    name: "NextNamaz",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "NextNamazCore"),
        .executableTarget(name: "NextNamaz", dependencies: ["NextNamazCore"]),
        .testTarget(name: "NextNamazCoreTests", dependencies: ["NextNamazCore"]),
    ]
)
