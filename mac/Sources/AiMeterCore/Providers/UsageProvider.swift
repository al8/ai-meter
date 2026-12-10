import Foundation

/// Where one AI company's usage comes from. Each company has its own folder
/// under Providers/ with a type conforming to this; the app polls each one
/// on its own schedule, shows it in the panel, and sends it to the display
/// as its own screen.
///
/// To add a company: a folder here with its provider, a line in the app's
/// provider list, and a screen in the firmware (firmware/src/sources/).
public protocol UsageProvider: Sendable {
    /// Stable identifier, used to keep each provider's state apart.
    var id: String { get }
    /// Its name in the panel, e.g. "Claude Code".
    var displayName: String { get }
    /// The display's `s` key for this provider's messages (docs/protocol.md).
    /// nil for the display's default screen, Antigravity, so displays with
    /// older firmware still understand its messages.
    var deviceSource: String? { get }
    /// How often to ask.
    var pollInterval: Duration { get }
    /// Never ask more often than this, even when the panel opens or the Mac
    /// wakes: some sources are rate limited.
    var minimumGap: Duration { get }

    func fetchUsage() async throws(UsageError) -> UsageReport
}

/// Why a provider couldn't read usage, in words for the panel and the
/// display's status line.
public struct UsageError: Error, Sendable, Equatable {
    /// One line, at most about 60 characters: the display shows it as is.
    public let summary: String
    /// What to do about it, for the panel; nil when there's nothing to add.
    public let hint: String?
    /// Don't ask again before this many seconds, when the source said so.
    public let retryAfter: TimeInterval?

    public init(summary: String, hint: String? = nil, retryAfter: TimeInterval? = nil) {
        self.summary = summary
        self.hint = hint
        self.retryAfter = retryAfter
    }
}
