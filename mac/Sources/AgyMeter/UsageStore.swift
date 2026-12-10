import AppKit
import AgyMeterBLE
import AgyMeterCore
import Observation

/// Polls `agy usage`, holds the latest reading for the views, and sends each
/// result to the display.
@MainActor @Observable
final class UsageStore {
    /// The last good reading. Kept when a later poll fails, so the meters
    /// still show something (marked stale) through a brief outage.
    private(set) var report: UsageReport?
    private(set) var error: AgyError?
    private(set) var isRefreshing = false
    private(set) var lastAttempt: Date?
    /// Advances every 30 s, so a reset that passes between polls shows.
    private(set) var now = Date()

    static let pollInterval: Duration = .seconds(60)
    static let tickInterval: Duration = .seconds(30)

    private let cli = AgyCLI()
    /// The display, if there is one; nil in the snapshot.
    @ObservationIgnored private let display: DisplayLink?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?

    /// `polling: false` makes a store that only refreshes when asked, for
    /// the snapshot.
    init(polling: Bool = true, display: DisplayLink? = nil) {
        self.display = display
        guard polling else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: Self.pollInterval)
            }
        }
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.tickInterval)
                self?.now = Date()
            }
        }
        // Readings taken before sleep are stale on wake; don't wait a minute.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer {
            isRefreshing = false
            lastAttempt = Date()
            now = Date()
        }
        do {
            let fresh = try await cli.fetchUsage()
            report = fresh
            error = nil
            display?.send(DevicePayload.reading(Self.mainGroupFirst(fresh), at: Date(), clock: .at(Date())))
        } catch {
            self.error = error
            display?.send(DevicePayload.failure(error.summary, clock: .at(Date())))
        }
    }

    /// The group the menu bar shows: Gemini, or the first if none is named so.
    static func mainGroup(of report: UsageReport) -> QuotaGroup? {
        report.groups.first { $0.name.localizedCaseInsensitiveContains("gemini") } ?? report.groups.first
    }

    /// The report with the menu bar's group first: the display shows the
    /// first group in detail.
    static func mainGroupFirst(_ report: UsageReport) -> UsageReport {
        guard let main = mainGroup(of: report) else { return report }
        let rest = report.groups.filter { $0.id != main.id }
        return UsageReport(groups: [main] + rest, fetchedAt: report.fetchedAt)
    }

    /// Refresh when the panel opens, unless a reading is already fresh.
    func refreshIfOlder(than seconds: TimeInterval) async {
        if let lastAttempt, Date().timeIntervalSince(lastAttempt) < seconds { return }
        await refresh()
    }

    /// Menu bar text: what's left of the Gemini group's 5-hour limit,
    /// "91%". The panel has the other groups. Falls back to the first group
    /// if none is named Gemini. "?%" when the last refresh failed (the
    /// panel says why) or there's nothing to show; "…" before the first read.
    func menuBarText(at now: Date) -> String {
        if error != nil { return "?%" }
        guard let report else { return "…" }
        guard let group = Self.mainGroup(of: report), let fiveHour = group.fiveHour
        else { return "?%" }
        return Format.percent(fiveHour.current(at: now).remaining)
    }
}
