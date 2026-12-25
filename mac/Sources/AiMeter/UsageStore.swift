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
    /// Off until turned on, for a source with an `optIn`. Its last reading
    /// stays, unseen, for turning it on again.
    fileprivate(set) var isOff: Bool
    /// The panel shows what to know before turning it on.
    var confirmingTurnOn = false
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
        isOff = provider.optIn.map { !UserDefaults.standard.bool(forKey: $0.settingKey) } ?? false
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

    /// Called after every refresh, every tick, and when a source is turned on
    /// or off, for `limits.json`.
    @ObservationIgnored var onUpdate: (() -> Void)?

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
                self?.updateTooltip()
                self?.onUpdate?()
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
        guard !source.isOff else { return tellDisplay(source) }
        guard !source.isRefreshing, source.mayAsk(at: Date()) else { return }
        source.isRefreshing = true
        defer {
            source.isRefreshing = false
            source.lastAttempt = Date()
            now = Date()
            updateTooltip()
            tellDisplay(source)
            onUpdate?()
        }
        do {
            source.report = try await source.provider.fetchUsage()
            source.error = nil
            source.notBefore = nil
        } catch {
            // Turned off meanwhile: keep what there was.
            guard !source.isOff else { return }
            source.error = error
            source.notBefore = error.retryAfter.map { Date().addingTimeInterval($0) }
        }
    }

    /// Turns a source with an `optIn` on or off, and remembers it.
    func setOn(_ on: Bool, _ source: ProviderState) async {
        guard let optIn = source.provider.optIn else { return }
        UserDefaults.standard.set(on, forKey: optIn.settingKey)
        source.isOff = !on
        source.confirmingTurnOn = false
        updateTooltip()
        // Its last reading, in case it's too soon to ask for a new one.
        tellDisplay(source)
        onUpdate?()
        if on { await refresh(source) }
    }

    /// Sends the display what the source has now.
    private func tellDisplay(_ source: ProviderState) {
        guard source.provider.showsOnDisplay, let display else { return }
        let deviceSource = source.provider.deviceSource
        let clock = DeviceClock.at(Date())
        let message: Data
        if source.isOff || source.error?.offersRetry == true {
            // Hides the source's screen rather than showing an error there
            // (docs/protocol.md).
            message = DevicePayload.absent(source: deviceSource, clock: clock)
        } else if let error = source.error {
            message = DevicePayload.failure(error.summary, clock: clock, source: deviceSource)
        } else if let report = source.report {
            message = DevicePayload.reading(Self.mainGroupFirst(report), at: Date(), clock: clock, source: deviceSource)
        } else {
            return
        }
        display.send(message, slot: "source:" + (deviceSource ?? ""))
    }

    /// The report with the menu bar's group first: the display shows the
    /// first group of each provider.
    static func mainGroupFirst(_ report: UsageReport) -> UsageReport {
        guard let main = report.mainGroup else { return report }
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

    /// The menu bar's number and tooltip: the 5-hour limit closest to being
    /// used up, as `MenuBarText` decides.
    func menuBarReading(at now: Date) -> MenuBarReading {
        MenuBarText.reading(for: sources.filter { !$0.isOff }.map {
            MenuBarText.Source(name: $0.provider.displayName, report: $0.report, error: $0.error)
        }, at: now)
    }

    func menuBarText(at now: Date) -> String { menuBarReading(at: now).text }

    /// Puts the menu bar reading's tooltip on the status item, which
    /// MenuBarExtra's label can't do itself.
    func updateTooltip() {
        StatusItemTooltip.set(menuBarReading(at: Date()).tooltip)
    }
}
