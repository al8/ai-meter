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
        let result = await Self.run(executable, arguments: ["usage", "--json"], timeout: timeout)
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
                    throw .failed(status: status, message: Self.lastLines(stderr))
                }
            }
            return try UsageParser.parse(stdout)
        }
    }

    // MARK: Process

    enum RunResult {
        case launchFailed
        case timedOut
        case exited(status: Int32, stdout: Data, stderr: Data)
    }

    static func run(_ executable: URL, arguments: [String], timeout: TimeInterval) async -> RunResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                process.standardInput = FileHandle.nullDevice
                let out = Pipe(), err = Pipe()
                process.standardOutput = out
                process.standardError = err

                do { try process.run() } catch {
                    continuation.resume(returning: .launchFailed)
                    return
                }

                let killed = Flag()
                let killer = DispatchWorkItem {
                    if process.isRunning {
                        killed.set()
                        process.terminate()
                    }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)

                // Drain both pipes at once so a full stderr can't stall stdout.
                let stderrData = Box()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async {
                    stderrData.data = err.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                let stdoutData = out.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                process.waitUntilExit()
                killer.cancel()

                if killed.isSet {
                    continuation.resume(returning: .timedOut)
                } else {
                    continuation.resume(returning: .exited(
                        status: process.terminationStatus, stdout: stdoutData, stderr: stderrData.data))
                }
            }
        }
    }

    static func lastLines(_ data: Data, count: Int = 3) -> String {
        String(decoding: data, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .suffix(count)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

private final class Box: @unchecked Sendable {
    var data = Data()
}
