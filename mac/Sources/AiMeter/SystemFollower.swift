import AiMeterBLE
import AiMeterCore
import Foundation

/// Sends Mac CPU, thermal pressure, memory pressure, and swap I/O metrics to
/// the display once a second while Bluetooth is connected, for the display's
/// system screen (docs/protocol.md).
@MainActor
final class SystemFollower {
    private let display: DisplayLink
    private let sampler = SystemMetricsSampler()
    private var task: Task<Void, Never>?

    /// How often system metrics are sampled and sent.
    static let interval: Duration = .seconds(1)

    init(display: DisplayLink) {
        self.display = display
    }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    private func tick() {
        guard case .connected = display.state else { return }
        let now = Date()
        let metrics = sampler.sample()
        display.send(DevicePayload.system(metrics, clock: .at(now)), slot: "system")
    }
}
