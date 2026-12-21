import Foundation

/// Your Claude plan's own limits, as Claude Code's `/usage` shows them: the
/// 5-hour session and the weekly limit.
///
/// It reads the sign-in Claude Code keeps in the login Keychain ("Claude
/// Code-credentials") through Apple's `security` tool, so the one-time
/// Keychain permission belongs to that tool and survives rebuilds of this
/// app. Then it asks Anthropic's usage endpoint with it. Read-only: the token
/// is never refreshed (Claude Code owns it), stored, logged, or sent
/// anywhere but api.anthropic.com.
///
/// Off until the user turns it on (`optIn`): Anthropic doesn't document this
/// endpoint, and its terms restrict other apps' use of plan sign-ins.
public struct ClaudeCodeProvider: UsageProvider {
    public let id = "claude"
    public let displayName = "Claude Code"
    public let deviceSource: String? = "claude"
    /// The endpoint is rate limited and shared with Claude Code itself.
    public let pollInterval: Duration = .seconds(180)
    public let minimumGap: Duration = .seconds(120)

    static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    static let keychainService = "Claude Code-credentials"
    static let security = URL(fileURLWithPath: "/usr/bin/security")

    public let optIn: OptIn? = OptIn(
        settingKey: Self.enabledKey,
        warnings: [
            "AiMeter will read Claude Code's sign-in from your keychain, and use it to ask Anthropic for your limits. It isn't stored or sent anywhere else.",
            "Anthropic doesn't document this, and its terms restrict other apps from using plan sign-ins. It could stop working, or affect your account.",
        ],
        terms: URL(string: "https://code.claude.com/docs/en/legal-and-compliance")!)

    static let enabledKey = "claudeUsageEnabled"
    private let isOn: @Sendable () -> Bool
    private let keychainTool: URL

    public init() {
        self.init(isOn: { UserDefaults.standard.bool(forKey: Self.enabledKey) })
    }

    init(isOn: @escaping @Sendable () -> Bool, keychainTool: URL = Self.security) {
        self.isOn = isOn
        self.keychainTool = keychainTool
    }

    public func fetchUsage() async throws(UsageError) -> UsageReport {
        guard isOn() else { throw Self.turnedOff }
        let credentials = try await readCredentials()
        // Turned off while the keychain's question was open.
        guard isOn() else { throw Self.turnedOff }
        if credentials.isExpired(at: Date()) {
            throw UsageError(
                summary: "Claude Code sign-in expired",
                hint: "Claude Code renews its sign-in when you use it. Run `claude` once, then refresh."
            )
        }
        return try await fetch(with: credentials)
    }

    static let turnedOff = UsageError(summary: "Claude Code usage is off")

    private func readCredentials() async throws(UsageError) -> ClaudeCodeUsageParser.Credentials {
        // Long enough to answer the Keychain's permission prompt.
        let outcome = await ProcessRunner.run(
            keychainTool, arguments: ["find-generic-password", "-s", Self.keychainService, "-w"], timeout: 60)
        if case .exited(0, let stdout, _) = outcome {
            if let credentials = ClaudeCodeUsageParser.credentials(from: stdout) { return credentials }
            throw UsageError(summary: "Couldn't read Claude Code's sign-in",
                             hint: "The Keychain item \"\(Self.keychainService)\" isn't in the expected format.")
        }
        if case .exited(let status, _, _) = outcome { throw Self.keychainError(status: status) }
        throw Self.keychainError(status: nil)
    }

    /// Why `security` didn't give the sign-in: its exit status, or nil when
    /// it didn't run or answer.
    static func keychainError(status: Int32?) -> UsageError {
        if status == 44 {
            // errSecItemNotFound: Claude Code isn't set up on this Mac. The
            // panel offers Retry, and the display hides the Claude screen.
            return UsageError(summary: "Claude Code isn't signed in",
                              hint: "Sign in to Claude Code (run `claude`) to see its usage.",
                              offersRetry: true)
        }
        return UsageError(
            summary: "Couldn't read Claude Code's sign-in",
            hint: "macOS asks whether \"security\" may use \"\(Self.keychainService)\" in your keychain: choose Always Allow, then refresh."
        )
    }

    private func fetch(with credentials: ClaudeCodeUsageParser.Credentials) async throws(UsageError) -> UsageReport {
        var request = URLRequest(url: Self.usageURL, timeoutInterval: 20)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("AiMeter/\(Self.version)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.session.data(for: request)
        } catch {
            throw UsageError(summary: "Can't reach api.anthropic.com",
                             hint: (error as NSError).localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200:
            if let report = ClaudeCodeUsageParser.usage(from: data) { return report }
            throw UsageError(summary: "Couldn't read Claude's usage answer")
        case 401, 403:
            throw UsageError(
                summary: "Claude Code sign-in was refused",
                hint: "Claude Code renews its sign-in when you use it. Run `claude` once, then refresh."
            )
        case 429:
            let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After")
            let wait = header.flatMap(TimeInterval.init) ?? 600
            throw UsageError(summary: "Claude usage: asked too often, waiting",
                             hint: "Anthropic asked to wait before asking again.", retryAfter: wait)
        default:
            throw UsageError(summary: "Claude usage: HTTP \(status)")
        }
    }

    /// No cookies, no cache: nothing about the request is kept.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
