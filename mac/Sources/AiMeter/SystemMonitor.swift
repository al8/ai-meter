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
    /// The apps using the most memory, for the RAM % tooltip. Read every
    /// 5 seconds, and only while the panel shows it (`watchTopApps`); empty
    /// before the first read.
    private(set) var topApps: [AppMemory] = []

    /// Called after each sample, for the display.
    @ObservationIgnored var onSample: ((SystemMetrics) -> Void)?
    /// Called when `pressure` changes, for `limits.json`.
    @ObservationIgnored var onPressureChange: (() -> Void)?

    @ObservationIgnored private let sampler = SystemMetricsSampler()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var topAppsTask: Task<Void, Never>?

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

    /// Reads the top apps now and every 5 seconds while `on`. A read takes
    /// about 30 ms, so it runs off the main thread, and not at all while the
    /// panel is closed.
    func watchTopApps(_ on: Bool) {
        topAppsTask?.cancel()
        topAppsTask = nil
        guard on else { return }
        topAppsTask = Task { [weak self] in
            while !Task.isCancelled {
                let apps = await Task.detached(priority: .utility) { AppMemory.top(5) }.value
                guard !Task.isCancelled else { return }
                self?.topApps = apps
                try? await Task.sleep(for: .seconds(5))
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
        if newPressure != pressure {
            pressure = newPressure
            onPressureChange?()
        }
        onSample?(metrics)
    }
}
