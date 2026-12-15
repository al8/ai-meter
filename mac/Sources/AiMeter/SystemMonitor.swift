import AiMeterCore
import Foundation
import Observation

/// Samples the Mac's CPU, thermal pressure and memory once a second from
/// launch and keeps the last 2 minutes, so the panel's CPU and Memory
/// bubbles have a full sparkline the moment it opens. The one sampler also
/// feeds the display (`SystemFollower`): CPU % comes from the change between
/// two samples, so two samplers would each see half the picture.
@MainActor
@Observable
final class SystemMonitor {
    private(set) var latest: SystemMetrics?
    private(set) var history = SystemHistory()
    /// Thermal and memory pressure for the menu bar label. Set only when a
    /// level changes, so the label isn't redrawn every second.
    private(set) var pressure = MenuBarPressure.normal

    /// Called after each sample, for the display.
    @ObservationIgnored var onSample: ((SystemMetrics) -> Void)?

    @ObservationIgnored private let sampler = SystemMetricsSampler()
    @ObservationIgnored private var task: Task<Void, Never>?

    static let interval: Duration = .seconds(1)

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.interval)
                self?.tick()
            }
        }
    }

    /// Takes one sample now. The sampler primes its counters when it's made,
    /// so this has a real CPU % as long as it comes a moment after `init`.
    func tick() {
        let metrics = sampler.sample()
        latest = metrics
        history.push(metrics)
        let newPressure = MenuBarPressure(metrics)
        if newPressure != pressure { pressure = newPressure }
        onSample?(metrics)
    }
}
