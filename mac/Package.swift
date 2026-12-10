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
        // Reads usage limits, one provider per AI company (Providers/:
        // Antigravity through `agy usage --json`, Claude Code through its
        // usage endpoint), and builds the messages for the display. No UI
        // and no Bluetooth.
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
