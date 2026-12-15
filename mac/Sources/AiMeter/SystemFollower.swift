import AiMeterBLE
import AiMeterCore
import Foundation

/// Sends each of `SystemMonitor`'s once-a-second samples (CPU, thermal
/// pressure, memory pressure, swap I/O) to the display while Bluetooth is
/// connected, for its Summary and System screens (docs/protocol.md).
@MainActor
final class SystemFollower {
    private let display: DisplayLink
    private let monitor: SystemMonitor

    init(display: DisplayLink, monitor: SystemMonitor) {
        self.display = display
        self.monitor = monitor
    }

    func start() {
        monitor.onSample = { [weak self] metrics in
            self?.send(metrics)
        }
    }

    private func send(_ metrics: SystemMetrics) {
        guard case .connected = display.state else { return }
        display.send(DevicePayload.system(metrics, clock: .at(Date())), slot: "system")
    }
}
