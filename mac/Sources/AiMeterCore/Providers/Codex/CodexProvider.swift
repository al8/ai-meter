import Foundation

/// Your ChatGPT plan's Codex limits, from the installed Codex CLI (see
/// `CodexCLI`). The panel and the desk display show them; while the CLI
/// is missing, the display hides its Codex screen.
public struct CodexProvider: UsageProvider {
    public let id = "codex"
    public let displayName = "Codex"
    public let deviceSource: String? = "codex"
    /// Each read is one request from Codex to OpenAI.
    public let pollInterval: Duration = .seconds(120)
    public let minimumGap: Duration = .seconds(0)

    private let makeCLI: @Sendable () -> CodexCLI

    /// The CLI is looked for on every read, so installing it while AiMeter
    /// runs takes effect at the next try (or the panel's Retry).
    public init(makeCLI: @escaping @Sendable () -> CodexCLI = { CodexCLI() }) {
        self.makeCLI = makeCLI
    }

    public func fetchUsage() async throws(UsageError) -> UsageReport {
        do {
            return try await makeCLI().fetchUsage()
        } catch {
            if error == .notInstalled {
                throw UsageError(summary: error.summary,
                                 hint: "Install the Codex CLI to see Codex usage.",
                                 offersRetry: true)
            }
            throw UsageError(summary: error.summary, hint: Self.hint(for: error))
        }
    }

    static func hint(for error: CodexError) -> String {
        switch error {
        case .refused:
            "Check that Codex is signed in with ChatGPT: run `codex login status` in a terminal."
        default:
            "Run `codex login status` in a terminal to check that Codex works."
        }
    }
}
