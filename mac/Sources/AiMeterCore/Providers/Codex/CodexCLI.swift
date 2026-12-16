import Foundation

/// Asks the installed Codex CLI for your plan's limits: it starts
/// `codex app-server` (JSON-RPC over stdin and stdout, not a network
/// server), sends `initialize` and `account/rateLimits/read`, takes the
/// answer, and ends the process. Codex makes the request to OpenAI with its
/// own sign-in, so AiMeter never handles a token. Read-only.
public struct CodexCLI: Sendable {
    public let executable: URL?
    public let timeout: TimeInterval

    public init(executable: URL? = CodexCLI.locate(), timeout: TimeInterval = 30) {
        self.executable = executable
        self.timeout = timeout
    }

    /// Where to find `codex`. A menu bar app doesn't get the login shell's
    /// PATH, so the usual install places are checked by name: `$CODEX_PATH`,
    /// Homebrew's bin folders, the common npm and user bin folders, then
    /// anything else on PATH. The copy inside the VS Code extension isn't
    /// used: only an installed CLI.
    public static func locate(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> URL? {
        var candidates: [String] = []
        if let explicit = environment["CODEX_PATH"], !explicit.isEmpty { candidates.append(explicit) }
        candidates += ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
        candidates += [".local/bin/codex", ".npm-global/bin/codex", ".volta/bin/codex", ".bun/bin/codex"]
            .map { home.appendingPathComponent($0).path }
        candidates += (environment["PATH"] ?? "")
            .split(separator: ":")
            .map { "\($0)/codex" }
        return candidates.first(where: isExecutable).map { URL(fileURLWithPath: $0) }
    }

    /// The lines sent to `codex app-server`, one JSON-RPC message each.
    static let requestLines: [String] = [
        #"{"id":0,"method":"initialize","params":{"clientInfo":{"name":"aimeter","title":"AiMeter","version":"1"}}}"#,
        #"{"method":"initialized"}"#,
        #"{"id":1,"method":"account/rateLimits/read"}"#,
    ]

    public func fetchUsage() async throws(CodexError) -> UsageReport {
        guard let executable else { throw .notInstalled }
        let outcome = await Self.ask(executable, timeout: timeout)
        switch outcome {
        case .launchFailed: throw .notInstalled
        case .timedOut: throw .timedOut
        case .answered(let line): return try CodexUsageParser.parse(line)
        case .ended(let status, let stderr):
            let message = ProcessRunner.lastLines(stderr)
            throw .failed(status: status, message: message)
        }
    }

    enum Outcome {
        case launchFailed
        case timedOut
        /// The line holding the answer to `account/rateLimits/read`.
        case answered(Data)
        /// The process ended without answering.
        case ended(status: Int32, stderr: Data)
    }

    /// Runs `codex app-server`, writes the requests, and reads stdout line by
    /// line until the answer with id 1 arrives. stdin stays open until then:
    /// the server stops as soon as its input ends.
    static func ask(_ executable: URL, timeout: TimeInterval) async -> Outcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = ["app-server"]
                process.environment = environment(for: executable)
                let input = Pipe(), out = Pipe(), err = Pipe()
                process.standardInput = input
                process.standardOutput = out
                process.standardError = err

                do { try process.run() } catch {
                    continuation.resume(returning: .launchFailed)
                    return
                }

                let timedOut = Flag()
                let killer = DispatchWorkItem {
                    if process.isRunning {
                        timedOut.set()
                        process.terminate()
                    }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)

                let stderrData = Box()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async {
                    stderrData.data = err.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                // If codex exits at once, writing to it must fail quietly,
                // not raise SIGPIPE and take the app down.
                _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                let payload = Data((requestLines.joined(separator: "\n") + "\n").utf8)
                try? input.fileHandleForWriting.write(contentsOf: payload)

                let answer = readAnswer(from: out.fileHandleForReading)
                try? input.fileHandleForWriting.close()
                if process.isRunning { process.terminate() }
                // Drain what's left so the process can exit.
                _ = out.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                process.waitUntilExit()
                killer.cancel()

                if let answer {
                    continuation.resume(returning: .answered(answer))
                } else if timedOut.isSet {
                    continuation.resume(returning: .timedOut)
                } else {
                    continuation.resume(returning: .ended(status: process.terminationStatus, stderr: stderrData.data))
                }
            }
        }
    }

    /// Reads lines until one is the reply to request 1; nil if output ends first.
    private static func readAnswer(from handle: FileHandle) -> Data? {
        var buffer = Data()
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { return nil }
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                if CodexUsageParser.isReply(Data(line), to: 1) { return Data(line) }
            }
        }
    }

    /// The npm package's `codex` is a Node script, and a menu bar app's PATH
    /// has no Node, so the CLI's own folder and Homebrew's go first.
    private static func environment(for executable: URL) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extra = [executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin"]
        env["PATH"] = (extra + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        return env
    }
}

public enum CodexError: Error, Sendable, Equatable {
    /// No `codex` binary in any of the places looked.
    case notInstalled
    /// No answer before the timeout; the process was stopped.
    case timedOut
    /// The process ended without answering; carries the end of its stderr.
    case failed(status: Int32, message: String)
    /// Codex answered with an error (not signed in, say); carries its message.
    case refused(String)
    /// An answer that isn't the expected JSON.
    case unreadable(String)

    public var summary: String {
        switch self {
        case .notInstalled: "Codex CLI not found"
        case .timedOut: "Codex took too long to answer"
        case .failed(let status, let message):
            message.isEmpty ? "codex exited with status \(status)" : message
        case .refused(let message): message.isEmpty ? "Codex couldn't read usage" : message
        case .unreadable(let detail): "Couldn't read Codex's answer: \(detail)"
        }
    }
}
