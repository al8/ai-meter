import Foundation

/// What a source's section in the panel shows, from its last good reading
/// and its latest error. The panel's `ProviderSection` draws one of these;
/// deciding which lives here so it can be tested.
public enum SectionContent: Sendable, Equatable {
    /// The user hasn't turned this source on, or has turned it off.
    case off
    /// No reading and no error yet: the first read is under way.
    case loading
    /// The meters. `staleBecause` is set when the latest refresh failed and
    /// the numbers are from an earlier one; the panel shows a banner.
    case meters(UsageReport, staleBecause: UsageError?)
    /// Something the source needs is missing (the Codex CLI, say): what to
    /// do, and a Retry button.
    case retry(String)
    /// The read failed and there's no earlier reading to show.
    case error(UsageError)

    public init(report: UsageReport?, error: UsageError?, isOff: Bool = false) {
        if isOff {
            self = .off
        } else if let report {
            // An earlier reading beats any error, even one that offers
            // Retry: the numbers are still worth seeing.
            self = .meters(report, staleBecause: error)
        } else if let error, error.offersRetry {
            self = .retry(error.hint ?? error.summary)
        } else if let error {
            self = .error(error)
        } else {
            self = .loading
        }
    }
}
