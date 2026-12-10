import Foundation

/// Runs the Antigravity CLI's `agy usage --json`, the same quota report
/// `agy usage` prints. Read-only: it never changes anything in Antigravity.
public struct AgyCLI: Sendable {
    public let executable: URL?
    /// `agy usage` takes about 3 s when healthy.
    public let timeout: TimeInterval

    public init(executable: URL? = AgyCLI.locate(), timeout: TimeInterval = 30) {
        self.executable = executable
        self.timeout = timeout
    }

    /// Where to find `agy`. A menu bar app doesn't get the login shell's
    /// PATH, so the usual install places are checked by name: `$AGY_PATH`,
    /// then `~/.gemini/bin/agy` (where Antigravity installs it), then the
    /// common bin folders and anything else on PATH.
    public static func locate(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> URL? {
        var candidates: [String] = []
        if let explicit = environment["AGY_PATH"], !explicit.isEmpty { candidates.append(explicit) }
        candidates.append(home.appendingPathComponent(".gemini/bin/agy").path)
        candidates += ["/opt/homebrew/bin/agy", "/usr/local/bin/agy"]
        candidates += (environment["PATH"] ?? "")
            .split(separator: ":")
            .map { "\($0)/agy" }
        return candidates.first(where: isExecutable).map { URL(fileURLWithPath: $0) }
    }

    public func fetchUsage() async throws(AgyError) -> UsageReport {
        guard let executable else { throw .notInstalled }
        let result = await ProcessRunner.run(executable, arguments: ["usage", "--json"], timeout: timeout)
        switch result {
        case .launchFailed:
            throw .notInstalled
        case .timedOut:
            throw .timedOut
        case .exited(let status, let stdout, let stderr):
            // A failing run may still print a JSON answer that says why.
            if status != 0 {
                do { return try UsageParser.parse(stdout) } catch {
                    if case .unsuccessful = error { throw error }
                    throw .failed(status: status, message: ProcessRunner.lastLines(stderr))
                }
            }
            return try UsageParser.parse(stdout)
        }
    }
}
