// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "AgyMeter",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AgyMeter", targets: ["AgyMeter"]),
        .library(name: "AgyMeterCore", targets: ["AgyMeterCore"]),
    ],
    targets: [
        // Reads Antigravity quota through `agy usage --json` and builds the
        // messages for the display. No UI and no Bluetooth.
        .target(name: "AgyMeterCore"),
        // The Bluetooth LE link to the display (docs/protocol.md). Sends
        // bytes; AgyMeterCore's DevicePayload makes them.
        .target(name: "AgyMeterBLE"),
        .executableTarget(name: "AgyMeter", dependencies: ["AgyMeterCore", "AgyMeterBLE"]),
        .testTarget(
            name: "AgyMeterCoreTests",
            dependencies: ["AgyMeterCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
