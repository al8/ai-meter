import AppKit
import AiMeterBLE
import AiMeterCore
import Observation

/// One provider's latest reading, for the views.
@MainActor @Observable
final class ProviderState: Identifiable {
    nonisolated let provider: any UsageProvider
    nonisolated var id: String { provider.id }

    /// The last good reading. Kept when a later poll fails, so the meters
    /// still show something (marked stale) through a brief outage.
    fileprivate(set) var report: UsageReport?
    fileprivate(set) var error: UsageError?
    fileprivate(set) var isRefreshing = false
    fileprivate(set) var lastAttempt: Date?
    /// Set when the source asked us to wait (rate limited).
    @ObservationIgnored fileprivate var notBefore: Date?
    /// The group currently selected in the panel's segmented switcher, or nil for the first.
    var selectedGroupID: String?
    /// Whether the provider's model-list hover tooltip is currently shown.
    var showingModelsInfo = false

    /// Resolves `selectedGroupID` against the latest report, falling back to the first group.
    var selectedGroup: QuotaGroup? {
        guard let groups = report?.groups else { return nil }
        if let id = selectedGroupID, let match = groups.first(where: { $0.id == id }) {
            return match
        }
        return groups.first
    }

    init(_ provider: any UsageProvider) {
        self.provider = provider
    }

    /// Whether a refresh now would respect the provider's minimum gap and
    /// any wait it asked for.
    fileprivate func mayAsk(at now: Date) -> Bool {
        if let notBefore, now < notBefore { return false }
        guard let lastAttempt else { return true }
        let gap = Double(provider.minimumGap.components.seconds)
        return now.timeIntervalSince(lastAttempt) >= gap
    }
}

/// Polls each usage provider on its own schedule, holds the latest readings
/// for the views, and sends each result to the display.
@MainActor @Observable
final class UsageStore {
    /// In the order the panel shows them. The first is the menu bar's.
    let sources: [ProviderState]
    /// Advances every 30 s, so a reset that passes between polls shows.
    private(set) var now = Date()

    static let tickInterval: Duration = .seconds(30)

    /// The display, if there is one; nil in the snapshot.
    @ObservationIgnored private let display: DisplayLink?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?

    /// The providers, in panel order; the first is the menu bar's.
    static func defaultProviders() -> [any UsageProvider] {
        [AntigravityProvider(), ClaudeCodeProvider(), CodexProvider()]
    }

    /// `polling: false` makes a store that only refreshes when asked, for
    /// the snapshot.
    init(providers: [any UsageProvider] = UsageStore.defaultProviders(),
         polling: Bool = true, display: DisplayLink? = nil) {
        self.sources = providers.map(ProviderState.init)
        self.display = display
        guard polling else { return }
        for source in sources {
            tasks.append(Task { [weak self] in
                while !Task.isCancelled {
                    await self?.refresh(source)
                    try? await Task.sleep(for: source.provider.pollInterval)
                }
            })
        }
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.tickInterval)
                self?.now = Date()
            }
        })
        // Readings taken before sleep are stale on wake; don't wait a minute.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    var isRefreshing: Bool { sources.contains { $0.isRefreshing } }

    /// Refreshes every provider that may be asked now.
    func refresh() async {
        await withTaskGroup(of: Void.self) { group in
            for source in sources {
                group.addTask { await self.refresh(source) }
            }
        }
    }

    func refresh(_ source: ProviderState) async {
        guard !source.isRefreshing, source.mayAsk(at: Date()) else { return }
        source.isRefreshing = true
        defer {
            source.isRefreshing = false
            source.lastAttempt = Date()
            now = Date()
        }
        let deviceSource = source.provider.deviceSource
        let display = source.provider.showsOnDisplay ? self.display : nil
        let slot = "source:" + (deviceSource ?? "")
        do {
            let fresh = try await source.provider.fetchUsage()
            source.report = fresh
            source.error = nil
            source.notBefore = nil
            display?.send(DevicePayload.reading(Self.mainGroupFirst(fresh), at: Date(), clock: .at(Date()),
                                                source: deviceSource), slot: slot)
        } catch {
            source.error = error
            source.notBefore = error.retryAfter.map { Date().addingTimeInterval($0) }
            // A missing tool hides the source's screen rather than showing
            // an error there (docs/protocol.md); only keyed sources can be hidden.
            if error.offersRetry, let deviceSource {
                display?.send(DevicePayload.absent(source: deviceSource, clock: .at(Date())), slot: slot)
            } else {
                display?.send(DevicePayload.failure(error.summary, clock: .at(Date()), source: deviceSource),
                              slot: slot)
            }
        }
    }

    /// The group the menu bar shows: Gemini, or the first if none is named so.
    static func mainGroup(of report: UsageReport) -> QuotaGroup? {
        report.groups.first { $0.name.localizedCaseInsensitiveContains("gemini") } ?? report.groups.first
    }

    /// The report with the menu bar's group first: the display shows the
    /// first group of each provider.
    static func mainGroupFirst(_ report: UsageReport) -> UsageReport {
        guard let main = mainGroup(of: report) else { return report }
        let rest = report.groups.filter { $0.id != main.id }
        return UsageReport(groups: [main] + rest, fetchedAt: report.fetchedAt)
    }

    /// Refresh when the panel opens, for providers whose reading is older.
    func refreshIfOlder(than seconds: TimeInterval) async {
        await withTaskGroup(of: Void.self) { group in
            for source in sources {
                if let last = source.lastAttempt, Date().timeIntervalSince(last) < seconds { continue }
                group.addTask { await self.refresh(source) }
            }
        }
    }

    /// Menu bar text: what's left of the first provider's (Antigravity's)
    /// Gemini 5-hour limit, "91%". The panel has the rest. Falls back to
    /// the first group if none is named Gemini. "?%" when the last refresh
    /// failed (the panel says why) or there's nothing to show; "…" before
    /// the first read.
    func menuBarText(at now: Date) -> String {
        guard let main = sources.first else { return "?%" }
        if main.error != nil { return "?%" }
        guard let report = main.report else { return "…" }
        guard let group = Self.mainGroup(of: report), let fiveHour = group.fiveHour
        else { return "?%" }
        return Format.percent(fiveHour.current(at: now).remaining)
    }
}
