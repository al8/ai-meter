import Foundation

/// Runs a command-line tool and collects what it prints, for the providers
/// that read usage through one (`agy`, `security`).
enum ProcessRunner {
    enum Outcome {
        case launchFailed
        case timedOut
        case exited(status: Int32, stdout: Data, stderr: Data)
    }

    static func run(_ executable: URL, arguments: [String], timeout: TimeInterval) async -> Outcome {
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
