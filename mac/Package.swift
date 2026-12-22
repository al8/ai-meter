// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "AiMeter",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AiMeter", targets: ["AiMeter"]),
        .library(name: "AiMeterCore", targets: ["AiMeterCore"]),
    ],
    targets: [
        // Reads usage limits, one provider per AI company (Providers/:
        // Antigravity through `agy usage --json`, Claude Code through its
        // usage endpoint, Codex through `codex app-server`), and builds the
        // messages for the display. No UI and no Bluetooth.
        .target(name: "AiMeterCore"),
        // The Bluetooth LE link to the display (docs/protocol.md). Sends
        // bytes; AiMeterCore's DevicePayload makes them.
        .target(name: "AiMeterBLE", dependencies: ["AiMeterCore"]),
        .executableTarget(name: "AiMeter", dependencies: ["AiMeterCore", "AiMeterBLE"]),
        .testTarget(
            name: "AiMeterCoreTests",
            dependencies: ["AiMeterCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
