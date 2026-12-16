import Foundation

/// Antigravity's quota, from `agy usage --json`: Gemini, and Claude/GPT
/// through Antigravity.
public struct AntigravityProvider: UsageProvider {
    public let id = "antigravity"
    public let displayName = "Antigravity"
    public let deviceSource: String? = nil
    public let pollInterval: Duration = .seconds(60)
    public let minimumGap: Duration = .seconds(0)

    private let cli: AgyCLI

    public init(cli: AgyCLI = AgyCLI()) {
        self.cli = cli
    }

    public func fetchUsage() async throws(UsageError) -> UsageReport {
        do {
            return try await cli.fetchUsage()
        } catch {
            if error == .notInstalled {
                // Not set up on this Mac: the panel offers Retry, and the
                // display hides the Antigravity screen.
                throw UsageError(summary: error.summary,
                                 hint: "Install Antigravity to see its usage.",
                                 offersRetry: true)
            }
            throw UsageError(summary: error.summary, hint: Self.hint(for: error))
        }
    }

    static func hint(for error: AgyError) -> String {
        switch error {
        case .notInstalled:
            "AiMeter reads quota with the Antigravity CLI. Install Antigravity so that ~/.gemini/bin/agy exists, or set AGY_PATH."
        case .unsuccessful:
            "Check that you're signed in: run `agy usage` in a terminal."
        default:
            "Run `agy usage` in a terminal to see what it says."
        }
    }
}
