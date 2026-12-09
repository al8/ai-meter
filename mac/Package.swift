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
        // Reads Antigravity quota through `agy usage --json`. No UI, so a
        // future BLE bridge to the ESP32 display can reuse it as is.
        .target(name: "AgyMeterCore"),
        .executableTarget(name: "AgyMeter", dependencies: ["AgyMeterCore"]),
        .testTarget(
            name: "AgyMeterCoreTests",
            dependencies: ["AgyMeterCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
