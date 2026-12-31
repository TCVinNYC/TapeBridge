// swift-tools-version:5.9
import PackageDescription

// TapeBridgeKit holds every decision that can be made without a screen or hardware, and is what the
// tests cover. TapeBridge is the app: devices, child processes and SwiftUI. The capture engine in
// Engine/ is a separate C program; scripts/build.sh puts all of it together.
let package = Package(
    name: "TapeBridge",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "TapeBridgeKit"),
        .executableTarget(name: "TapeBridge", dependencies: ["TapeBridgeKit"], exclude: ["Resources"]),
        .testTarget(name: "TapeBridgeKitTests", dependencies: ["TapeBridgeKit"]),
        .testTarget(name: "TapeBridgeTests", dependencies: ["TapeBridge"], resources: [.copy("Fixtures")]),
    ]
)
