import AiMeterCore
import Foundation
import os

/// Keeps `limits.json` in step with the readings, the menu bar's number and
/// the Mac's thermal and memory pressure, for other programs to read
/// (docs/limits-file.md).
@MainActor
final class LimitsFollower {
    private let store: UsageStore
    private let monitor: SystemMonitor
    private var writer = LimitsFileWriter()
    private var isReady = false
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "AiMeter", category: "limits-file")

    init(store: UsageStore, monitor: SystemMonitor) {
        self.store = store
        self.monitor = monitor
    }

    func start() {
        store.onUpdate = { [weak self] in self?.update() }
        monitor.onPressureChange = { [weak self] in self?.update() }
    }

    private func update() {
        // At launch, wait until every source has answered or failed once, so
        // the limits from last time don't briefly vanish from the file.
        if !isReady {
            guard store.sources.allSatisfy({ $0.isOff || $0.lastAttempt != nil }) else { return }
            isReady = true
        }
        let now = Date()
        let contents = LimitsFile.contents(sources: store.sources.map {
            LimitsFile.Source(id: $0.id, name: $0.provider.displayName, report: $0.report,
                              error: $0.error, isOff: $0.isOff)
        }, pressure: monitor.pressure, at: now)
        do {
            try writer.update(contents, at: now)
        } catch {
            log.error("Couldn't write limits.json: \(error.localizedDescription, privacy: .public)")
        }
    }
}
